Assumes the following format:

All data for a single experiment (could be many days, many sessions (demarcated by TTLs)), within a single folder.

In this folder, we have many .csv files with the format for naming conventions. The important information here is the date. All dates are unique (i.e. 13 of Sep 2026).:
LOG_Subject001_13_Sep_2026_15_11_03.csv

LOG file cols:
date,date_ms,comment

Within the LOG file, we have rows that contain 'digital input' in the comment col:
3:11:18 PM,54678612,"MouseLog-16C SN 2: t=15:11:18.582125 Digital input ch=1 state=1 port = 00000001"

Every time a comment of this format, which contains "Digital input", this is a TTL. Extract timestamp in terms of the date_ms col, and extract ch, state, and port.

Save to eventsAll with timestamp, ch, state, and port every time this comment appears.

In this folder, we also have a subfolder "Data" which contains subfolders "Neurologger" and "video".

In "Neurologger", folders are given names based on the date (all unique):
09132026

This contains a folder called "raw_files" which contains many .DF1 files. This is the raw data which will we use to extract the neural, acc, gyro, and audio data.

Output should be dumped to output_files.
A subfolder (naming convention as "09132026"), with a .mat saved.

This .mat file should contain

save(fullfile(save_folder, '09132026.mat'), 'neuralDataAll', ...
    'audioDataAll', ...
    'AccelerometerDataAll', 'GyroscopeDataAll', 'MagnetometerDataAll', ...
    'events', '-v7.3');

no concept of trials here.

currently loads like this, but basically timestamps should be accessible inside neuralDataAll and audioDataAll (same way of accessing as in gyro, for example)


trialNeuralX = neuralTimestampsAll(trials(tIdx).startNeuralIdx:trials(tIdx).endNeuralIdx);

trialAudioY = audioDataAll(trials(tIdx).startAudioIdx:trials(tIdx).endAudioIdx);
trialAudioX = audioTimestampsAll(trials(tIdx).startAudioIdx:trials(tIdx).endAudioIdx);

trialAccData = AccelerometerDataAll(trials(tIdx).startAccelIdx:trials(tIdx).endAccelIdx);
trialAccY = [vertcat(trialAccData.X) vertcat(trialAccData.Y) vertcat(trialAccData.Z)];
trialAccX = [trialAccData.timestamps]';

trialGyroData = GyroscopeDataAll(trials(tIdx).startGyroIdx:trials(tIdx).endGyroIdx);
trialGyroY = [vertcat(trialGyroData.X) vertcat(trialGyroData.Y) vertcat(trialGyroData.Z)];
trialGyroX = [trialGyroData.timestamps]';

trialMagData = MagnetometerDataAll(trials(tIdx).startMagIdx:trials(tIdx).endMagIdx);
trialMagY = [vertcat(trialMagData.X) vertcat(trialMagData.Y) vertcat(trialMagData.Z)];
trialMagX = [trialMagData.timestamps]';