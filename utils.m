classdef utils
    methods (Static)

        function [isPresent, idx] = isDataTypePresent(partitionInfo, datatype)
            % Checks if this data type (e.g. neural) is present in file
            % partition info is read from header, datatype is enum
            idx = find(cell2mat(arrayfun(@(x) x.DataType == uint32(datatype), partitionInfo, 'un', 0)));
            isPresent = ~isempty(idx);
        end

        function [neuralData, neuralTimestamps, audioData, audioTimestamps, AccelerometerData, GyroscopeData, MagnetometerData] = getAllData(folder, file)
            [neuralData, neuralTimestamps, audioData, audioTimestamps, AccelerometerData, GyroscopeData, MagnetometerData] = deal([]);
            
            basePath = 'Y:\Davi\Deuteron_Neurologger\code\BlockFormatScript_v1_2\BlockFormatScript_v1_2';
            eventDll = 'Event_File_Reader_9_2.dll';
            dllPath = fullfile(basePath, eventDll);

            magMax = MotionSensorConstants.Magnetometer9250Range; 
            [rawData] = ReadFileData(folder,file);
            [events] = ReadEvents(fullfile(folder, file), dllPath);
            startFileEvents = GetFileStartEvents(events);

            blockStartIndices = FindDataBlockStart(rawData);
            HeaderStruct = ExtractHeaderData(rawData, blockStartIndices);
            droppedBlocks = GetDroppedBlocks(blockStartIndices, HeaderStruct.SizeOfBlock, length(rawData));
            [blockStartIndices, HeaderStruct.Timestamp] = FixDroppedBlocks(rawData,...
                blockStartIndices, droppedBlocks, HeaderStruct.Timestamp, HeaderStruct.SizeOfBlock);
            numberOfBlocks = length(blockStartIndices);

            [isNeuralPresent, neuralIdx] = utils.isDataTypePresent(HeaderStruct.PartitionInfo, DataTypeEnum.NeuralData);
            if isNeuralPresent
                neuralMetaData = GetNeuralMetaData(startFileEvents);
                [neuralData, neuralTimestamps] = ExtractNeuralData(rawData, HeaderStruct, ...
                    neuralIdx, blockStartIndices, numberOfBlocks, neuralMetaData);
            end

            [isAudioPresent, audioIdx] = utils.isDataTypePresent(HeaderStruct.PartitionInfo, DataTypeEnum.Audio);
            if isAudioPresent
                audioMetaData = GetAudioMetaData(startFileEvents);
                [audioData, audioTimestamps] = ExtractAudioData(rawData, ...
                HeaderStruct, audioIdx, blockStartIndices, numberOfBlocks, ...
                audioMetaData);
            end

            [isMotionSensorPresent, msIdx] = utils.isDataTypePresent(HeaderStruct.PartitionInfo, DataTypeEnum.MotionSensor);
            if isMotionSensorPresent
                msMetaData = GetMsMetaData(startFileEvents, magMax);
                [AccelerometerData, GyroscopeData, MagnetometerData] = ...
                    ExtractMotionSensorData(rawData, HeaderStruct, msIdx, ...
                    blockStartIndices, numberOfBlocks, msMetaData);
            end
        end
        
        function flying_periods = detect_flying_periods(gyroX, gyroY, threshold, min_duration, strict)
            
            if nargin < 3
                threshold = 100;
            end
            if nargin < 4
                min_duration = 0.5;
            end
            if nargin < 5
                strict = false;
            end
            
            gyro_magnitude = sqrt(sum(gyroY.^2, 2));
            gyro_smooth = movmean(gyro_magnitude, max(1, round(length(gyro_magnitude) * 0.01)));
            
            flying_mask = gyro_smooth > threshold;
            
            diff_mask = diff([0; flying_mask; 0]);
            starts = find(diff_mask == 1);
            ends = find(diff_mask == -1) - 1;
            
            sr = 1 / median(diff(gyroX));
            min_samples = min_duration * sr;
            
            flying_periods = [];
            for i = 1:length(starts)
                duration = ends(i) - starts(i);
                if duration >= min_samples
                    flying_periods = [flying_periods; gyroX(starts(i)) gyroX(ends(i))];
                end
            end
            
            flying_periods(diff(flying_periods, [], 2) < 500 / sr, :) = [];
            
            if ~isempty(flying_periods)
                merged = flying_periods(1, :);
                for i = 2:size(flying_periods, 1)
                    if (flying_periods(i, 1) - merged(end, 2)) * sr < 1000
                        merged(end, 2) = flying_periods(i, 2);
                    else
                        merged = [merged; flying_periods(i, :)];
                    end
                end
                flying_periods = merged;
            end
            
            if strict && ~isempty(flying_periods)
                flying_periods = flying_periods(end, :);
            end
        end

        function l_ratio = calculate_waveclus_l_ratio(features, cluster_ids, target_id)
            is_target = (cluster_ids == target_id);
            
            cluster_spikes = features(is_target, :);
            noise_spikes = features(~is_target, :);
            
            N = size(cluster_spikes, 1);       
            D = size(features, 2);             
            
            if N <= D
                error('Not enough spikes in the cluster to calculate covariance.');
            end
            
            mu = mean(cluster_spikes, 1);
            sigma = cov(cluster_spikes);
            
            sigma = sigma + eye(D) * 1e-6;
            
            % squared Mahalanobis distance for all spikes outside this cluster
            diff = noise_spikes - mu;
            D_squared = sum((diff / sigma) .* diff, 2); 
            
            % L statistic using Chi-squared CDF survival function
            L = sum(1 - chi2cdf(D_squared, D));
            
            l_ratio = L / N;
        end

        function update_labels(ax, t_offset)
            ticks = ax.XTick;
            ax.XTickLabel = string((ticks - t_offset)/1000);
        end

        function [locs, pks] = click_detection(trial, audioTimestampsAll, audioDataAll)
            audioIdx1 = trial.startAudioIdx;
            audioIdx2 = trial.endAudioIdx;
            trialAudioX = audioTimestampsAll(audioIdx1:audioIdx2);
            trialAudioY = audioDataAll(audioIdx1:audioIdx2);

            thr = 0.85;
            mask = trialAudioY >= thr;

            locs = trialAudioX(mask);
            pks  = trialAudioY(mask);

            if ~isempty(locs)
                keep_idx = true(size(locs));
                last_kept_time = locs(1);
                
                for i = 2:length(locs)
                    if locs(i) < (last_kept_time + 16.0)
                        keep_idx(i) = false; 
                    else
                        last_kept_time = locs(i); 
                    end
                end
                
                locs = locs(keep_idx);
                pks = pks(keep_idx);
            end

            timeDiffs = locs(:)' - locs(:); 
            absDiffs = abs(timeDiffs);

            isValidPair = (absDiffs >= 16.0) & (absDiffs <= 30.0);

            keepPairIdx = any(isValidPair, 2);

            locs = locs(keepPairIdx);
            pks = pks(keepPairIdx);

            dropMask = false(size(locs));

            for i = 1:(length(locs) - 1)
                time_gap = locs(i+1) - locs(i);
                if time_gap >= 16.0 && time_gap <= 30.0
                    
                    segment_mask = (trialAudioX >= locs(i)) & (trialAudioX <= locs(i+1));
                    segment_audio = trialAudioY(segment_mask);
                    
                    if ~isempty(segment_audio)
                        seg_variance = var(segment_audio);
                        
                        if seg_variance > 0.002
                            dropMask(i) = true;
                            dropMask(i+1) = true;
                        end
                    end
                end
            end

            locs = locs(~dropMask);
            pks = pks(~dropMask);

        end
    end
end
