%% load
matFile = 'Y:\Davi\Rie_pilot\output_files\09132026\09132026.mat';   % path to saved session .mat

load(matFile, 'neuralDataAll', 'audioDataAll', ...
    'AccelerometerDataAll', 'GyroscopeDataAll', 'MagnetometerDataAll', 'events');

[outFolder, matName, ~] = fileparts(matFile);

% consistent X/Y/Z colors shared between gyro and accel subplots
axisColors = [0.85 0.10 0.10;   % X - red
              0.10 0.60 0.20;   % Y - green
              0.10 0.40 0.85];  % Z - blue

fprintf('loaded');

%% event alignment
% timestamps share the LOG's ms-since-midnight clock
% you can check this with ExtractTimestamps

isStartEvt = strcmp({events.ch}, 'start');
isStopEvt  = strcmp({events.ch}, 'stop');

startIdx = find(isStartEvt, 1);
stopIdx  = find(isStopEvt, 1);
if isempty(startIdx) || isempty(stopIdx)
    error('Could not find both a start and a stop event; cannot align timestamps.');
end
startMs = events(startIdx).timestamp;
stopMs  = events(stopIdx).timestamp;
stopRelSec = (stopMs - startMs) / 1000;

%% convert timestamps to seconds relative to the 'start' event
neuralTimeSec = (neuralDataAll.timestamps - startMs) / 1000;
audioTimeSec  = (audioDataAll.timestamps  - startMs) / 1000;
gyroTimeSec   = (GyroscopeDataAll.timestamps - startMs) / 1000;
accelTimeSec  = (AccelerometerDataAll.timestamps - startMs) / 1000;

isTTLEvt = ~isStartEvt & ~isStopEvt;
ttlEvents = events(isTTLEvt);
ttlRelSec = ([ttlEvents.timestamp] - startMs) / 1000;
keep = ttlRelSec >= 0 & ttlRelSec <= stopRelSec;   % ignore before start; keep within start-stop
ttlRelSec = ttlRelSec(keep);

fprintf('Stop time relative to start (from LOG events): %.3f s\n', stopRelSec);
fprintf('Neural data duration (from timestamps):        %.3f s\n', neuralTimeSec(end) - neuralTimeSec(1));

%% fig
fig = figure('Color', 'w', 'Position', [100 50 1100 900]);

% 1) first neural channel
ax1 = subplot(4,1,1);
plot(neuralTimeSec, neuralDataAll.data(:,1), 'k');
title('Neural - channel 1');
ylabel('Amplitude');

% 2) audio
ax2 = subplot(4,1,2);
plot(audioTimeSec, audioDataAll.data, 'Color', [0.4 0.4 0.4]);
title('Audio');
ylabel('Amplitude');

% 3) gyroscope X/Y/Z
ax3 = subplot(4,1,3);
hold(ax3, 'on');
plot(ax3, gyroTimeSec, GyroscopeDataAll.X, 'Color', axisColors(1,:), 'DisplayName', 'X');
plot(ax3, gyroTimeSec, GyroscopeDataAll.Y, 'Color', axisColors(2,:), 'DisplayName', 'Y');
plot(ax3, gyroTimeSec, GyroscopeDataAll.Z, 'Color', axisColors(3,:), 'DisplayName', 'Z');
hold(ax3, 'off');
title('Gyroscope');
ylabel('deg/s');
legend(ax3, 'show', 'Location', 'eastoutside');

% 4) accelerometer X/Y/Z
ax4 = subplot(4,1,4);
hold(ax4, 'on');
plot(ax4, accelTimeSec, AccelerometerDataAll.X, 'Color', axisColors(1,:), 'DisplayName', 'X');
plot(ax4, accelTimeSec, AccelerometerDataAll.Y, 'Color', axisColors(2,:), 'DisplayName', 'Y');
plot(ax4, accelTimeSec, AccelerometerDataAll.Z, 'Color', axisColors(3,:), 'DisplayName', 'Z');
hold(ax4, 'off');
title('Accelerometer');
xlabel('Time (s)');
ylabel('g');
legend(ax4, 'show', 'Location', 'eastoutside');

linkaxes([ax1 ax2 ax3 ax4], 'x');

% draw a vertical line on every subplot for each kept event
allAx = [ax1 ax2 ax3 ax4];
for a = 1:numel(allAx)
    for e = 1:numel(ttlRelSec)
        xline(allAx(a), ttlRelSec(e), 'Color', [0.9 0.5 0.1], 'LineStyle', '--');
    end
end

sgtitle(strrep(matName, '_', '\_'));

%% check for clipping in audio, gyro, and accel data
sigs = { ...
    'Audio',   audioDataAll.data,       audioTimeSec; ...
    'Gyro X',  GyroscopeDataAll.X,      gyroTimeSec; ...
    'Gyro Y',  GyroscopeDataAll.Y,      gyroTimeSec; ...
    'Gyro Z',  GyroscopeDataAll.Z,      gyroTimeSec; ...
    'Accel X', AccelerometerDataAll.X,  accelTimeSec; ...
    'Accel Y', AccelerometerDataAll.Y,  accelTimeSec; ...
    'Accel Z', AccelerometerDataAll.Z,  accelTimeSec};

fprintf('\n%-8s %12s %8s %10s %10s %12s %8s %10s %10s\n', ...
    'Signal', 'Min', 'N@min', 'N@min(s)', 'Run(s)', 'Max', 'N@max', 'N@max(s)', 'Run(s)');

for s = 1:size(sigs, 1)
    x   = double(sigs{s,2}(:));
    dt  = median(diff(double(sigs{s,3}(:))));
    ext = [min(x) max(x)];
    n = zeros(1,2);  runSec = zeros(1,2);
    for k = 1:2
        at = x == ext(k);
        n(k) = sum(at);
        d = diff([false; at; false]);
        runSec(k) = max(find(d == -1) - find(d == 1)) * dt;   % longest run
    end
    fprintf('%-8s %12.4g %8d %10.4f %10.4f %12.4g %8d %10.4f %10.4f\n', ...
        sigs{s,1}, ext(1), n(1), n(1)*dt, runSec(1), ext(2), n(2), n(2)*dt, runSec(2));
end

a = double(audioDataAll.data(:));
fprintf('\nAudio: %d samples == 1, %d samples > 1\n', sum(a == 1), sum(a > 1));