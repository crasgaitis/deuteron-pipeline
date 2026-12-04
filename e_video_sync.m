%% time cropping
% TTL that drives the sync ([] = any)
ttl_ch    = 1;
ttl_state = 1;
ttl_port  = [];

% video
% if Start is [], starts at the first frame of the video.
% If End is [], ends at the last frame of the video.
% Units in seconds (video time)
time_start = 10;
time_end   = [];

roi       = [];     % [x1 y1 x2 y2]; [] = select interactively
flick_thr = 2e5;    % absolute dip threshold; [] = automatic (flick_k)
flick_k   = 6;      % automatic threshold, x robust noise SD
flick_max = 0.5;    % s; dips longer than this are ignored (e.g. occlusion)
sync_tol  = [];     % s; flicker-TTL match tolerance, [] = 2 frames

[~, sessionDate] = fileparts(fileparts(char(video_path)));
load(fullfile(outputFolder, sessionDate, [sessionDate '.mat']), 'neuralDataAll', 'audioDataAll', 'GyroscopeDataAll', 'events');

v   = VideoReader(video_path);
fps = v.FrameRate;
if isempty(time_start), time_start = 0; end
if isempty(time_end),   time_end   = v.Duration; end
if isempty(sync_tol),   sync_tol   = 2 / fps; end

%% bounding box
% pops up a window to select bounding box for cropping video
% click on the top left corner of the bounding box, then the bottom right corner
v.CurrentTime = time_start;
f0 = readFrame(v);
if isempty(roi)
    hf = figure('Color', 'w');
    imshow(f0);
    title('Click top-left, then bottom-right of the LED box');
    [x, y] = ginput(2);
    roi = round([min(x) min(y) max(x) max(y)]);
    close(hf);
end
roi = max(roi, 1);
roi([1 3]) = min(roi([1 3]), v.Width);
roi([2 4]) = min(roi([2 4]), v.Height);
rows    = roi(2):roi(4);
cols    = roi(1):roi(3);
roiRect = [roi(1) roi(2) roi(3)-roi(1) roi(4)-roi(2)];

%% sync with the d_read_neurologger data
% save conversion info into the output_files folder as a diff matlab item
nEst = ceil((time_end - time_start) * fps) + 10;
frameTimes = nan(nEst, 1);
intensity  = nan(nEst, 1);
v.CurrentTime = time_start;
k = 0;
while hasFrame(v) && v.CurrentTime < time_end
    k = k + 1;
    frameTimes(k) = v.CurrentTime;
    f = readFrame(v);
    intensity(k) = sum(f(rows, cols, :), 'all', 'double');
end
ok         = ~isnan(frameTimes(1:k)) & ~isnan(intensity(1:k));
frameTimes = frameTimes(ok);
intensity  = intensity(ok);

% LED flickers = short dips below a running baseline
base  = movmedian(intensity, max(3, round(2 * fps)));
dip   = base - intensity;
if isempty(flick_thr)
    thr = flick_k * 1.4826 * median(abs(dip - median(dip)));
else
    thr = flick_thr;
end
d     = diff([false; dip > thr; false]);
on    = find(d == 1);
off   = find(d == -1) - 1;
isFlk = (frameTimes(off) - frameTimes(on)) <= flick_max;
flickSec = frameTimes(on(isFlk));

% selected TTLs (LOG clock, s since midnight)
ttl = events(cellfun(@isnumeric, {events.ch}));
sel = true(size(ttl));
if ~isempty(ttl_ch),    sel = sel & [ttl.ch]    == ttl_ch;    end
if ~isempty(ttl_state), sel = sel & [ttl.state] == ttl_state; end
if ~isempty(ttl_port),  sel = sel & strcmp({ttl.port}, num2str(ttl_port)); end
ttlSec = [ttl(sel).timestamp]' / 1000;

nF = numel(flickSec);
nT = numel(ttlSec);
if nF == 0 || nT == 0
    error('Need at least one LED flicker (%d found) and one TTL (%d found).', nF, nT);
end

% logSec = p(1) * videoSec + p(2)
[p, pairs, ambiguous] = alignEvents(flickSec, ttlSec, sync_tol);

predWin   = polyval(p, frameTimes([1 end]));
inWin     = ttlSec >= predWin(1) - sync_tol & ttlSec <= predWin(2) + sync_tol;
nM        = size(pairs, 1);
missedTTL = setdiff(find(inWin), pairs(:,2));
spurious  = setdiff((1:nF)', pairs(:,1));
resMs     = 1000 * (polyval(p, flickSec(pairs(:,1))) - ttlSec(pairs(:,2)));

fprintf('\n%d TTLs, %d LED flickers', nT, nF);
if nT ~= nF, fprintf('  -> MISMATCH of %d', abs(nT - nF)); end
fprintf('\n  matched:                     %d\n', nM);
fprintf('  TTLs before video window:    %d\n', sum(ttlSec < predWin(1) - sync_tol));
fprintf('  TTLs after video window:     %d\n', sum(ttlSec > predWin(2) + sync_tol));
fprintf('  TTLs in window, no flicker:  %d\n', numel(missedTTL));
fprintf('  flickers with no TTL:        %d\n', numel(spurious));
fprintf('  fit: log = %.8f * video + %.4f s  (drift %.1f ppm, residual SD %.2f ms)\n', ...
    p(1), p(2), (p(1) - 1) * 1e6, std(resMs));
if ambiguous
    warning('Alignment is ambiguous (another offset fits almost as well); TTL intervals may be too regular.');
end
if abs(p(1) - 1) > 0.01
    warning('Fitted slope %.4f is far from 1; check fps, ROI, or TTL selection.', p(1));
end

figure('Color', 'w', 'Position', [100 100 1100 350]);
plot(frameTimes, dip, 'k'); hold on;
yline(thr, 'r');
for t = ((ttlSec(inWin) - p(2)) / p(1))'
    xline(t, '--', 'Color', [0.9 0.5 0.1]);
end
flkOn = on(isFlk);
plot(flickSec(pairs(:,1)), dip(flkOn(pairs(:,1))), 'go');
plot(flickSec(spurious),   dip(flkOn(spurious)),   'rx');
xlabel('Video time (s)'); ylabel('Intensity dip');
title(sprintf('LED flickers: %d matched (o), %d unmatched (x); dashed = TTLs', nM, numel(spurious)));

startIdx = find(strcmp({events.ch}, 'start'), 1);
videoSync = struct();
videoSync.video_path   = char(video_path);
videoSync.time_start   = time_start;
videoSync.time_end     = time_end;
videoSync.fps          = fps;
videoSync.roi          = roi;
videoSync.ttl_ch       = ttl_ch;
videoSync.ttl_state    = ttl_state;
videoSync.ttl_port     = ttl_port;
videoSync.p            = p;                          % logSec = p(1)*videoSec + p(2)
videoSync.frameTimes   = frameTimes;                 % video s
videoSync.frameLogMs   = 1000 * polyval(p, frameTimes);
videoSync.frameRelSec  = [];                         % s relative to 'start' event
if ~isempty(startIdx)
    videoSync.frameRelSec = (videoSync.frameLogMs - events(startIdx).timestamp) / 1000;
end
videoSync.intensity    = intensity;
videoSync.flickSec     = flickSec;
videoSync.ttlSec       = ttlSec;
videoSync.pairs        = pairs;                      % [flicker idx, TTL idx]
videoSync.residualMs   = resMs;
videoSync.missedTTL    = missedTTL;
videoSync.spuriousFlk  = spurious;

syncFile = fullfile(outputFolder, sessionDate, [sessionDate '_videoSync.mat']);
save(syncFile, 'videoSync');
fprintf('Saved %s\n', syncFile);

%% sample video
% video (box around the bounding box) with neural ch1 + LED, audio, gyro underneath
% the signal panel is drawn once; each output frame = scaled video frame + panel + cursor
center_on_ttl = true;   % true = center sample_dur on TTL number ttl_num
ttl_num       = 1;      % which TTL inside the video (1 = first TTL in the video)
sample_start  = [];     % video s, used if center_on_ttl = false; [] = 2 s before first matched flicker
sample_dur    = 10;     % s
out_width     = 900;    % px; output width (video frame is scaled down to this)
save_mp4      = true;   % save to output_files/<date>/
show_live     = true;   % show frames while rendering

% TTLs outside the video are ignored; TTL 1 = first TTL inside the video
vidT   = [min(frameTimes) max(frameTimes)];
ttlAll = (ttlSec - p(2)) / p(1);
ttlVid = ttlAll(ttlAll >= vidT(1) & ttlAll <= vidT(2));
nIn    = numel(ttlVid);
fprintf('%d TTLs inside video (%.1f-%.1f s)\n', nIn, vidT);

if center_on_ttl
    if nIn == 0
        error('No selected TTLs fall inside the video; check the sync output.');
    end
    if ttl_num < 1 || ttl_num > nIn
        error('ttl_num must be 1-%d.', nIn);
    end
    sample_start = ttlVid(ttl_num) - sample_dur / 2;
elseif isempty(sample_start)
    if nM > 0, sample_start = flickSec(pairs(1,1)) - 2;
    else,      sample_start = vidT(1); end
end
sample_start = max(sample_start, vidT(1));
s1 = min(sample_start + sample_dur, vidT(2));

axisColors = [0.85 0.10 0.10; 0.10 0.60 0.20; 0.10 0.40 0.85];   % X/Y/Z
winMs  = 1000 * polyval(p, [sample_start s1]);
toVid  = @(ms) (double(ms) / 1000 - p(2)) / p(1);
inWinM = @(ms) double(ms) >= winMs(1) & double(ms) <= winMs(2);
ni = inWinM(neuralDataAll.timestamps);
ai = inWinM(audioDataAll.timestamps);
gi = inWinM(GyroscopeDataAll.timestamps);
fi = frameTimes >= sample_start & frameTimes <= s1;

% static signal panel
pfig = figure('Color', 'w', 'Units', 'pixels', 'Position', [100 100 out_width 600]);

axN = subplot(3, 1, 1);
yyaxis(axN, 'left');
plot(axN, toVid(neuralDataAll.timestamps(ni)), neuralDataAll.data(ni, 1), 'k');
ylabel(axN, 'Neural ch1');
yyaxis(axN, 'right');
plot(axN, frameTimes(fi), intensity(fi));
ylabel(axN, 'LED');

axA = subplot(3, 1, 2);
plot(axA, toVid(audioDataAll.timestamps(ai)), audioDataAll.data(ai), 'Color', [0.4 0.4 0.4]);
ylabel(axA, 'Audio');

axG = subplot(3, 1, 3);
hold(axG, 'on');
gt = toVid(GyroscopeDataAll.timestamps(gi));
plot(axG, gt, GyroscopeDataAll.X(gi), 'Color', axisColors(1,:), 'DisplayName', 'X');
plot(axG, gt, GyroscopeDataAll.Y(gi), 'Color', axisColors(2,:), 'DisplayName', 'Y');
plot(axG, gt, GyroscopeDataAll.Z(gi), 'Color', axisColors(3,:), 'DisplayName', 'Z');
hold(axG, 'off');
ylabel(axG, 'Gyro (deg/s)');
xlabel(axG, 'Video time (s)');
legend(axG, 'show', 'Location', 'eastoutside');

sigAx = [axN axA axG];
drawnow;
for a = 1:2, sigAx(a).Position([1 3]) = axG.Position([1 3]); end
linkaxes(sigAx, 'x');
xlim(axN, [sample_start s1]);
for a = 1:numel(sigAx)
    for j = find(ttlVid >= sample_start & ttlVid <= s1)'
        xline(sigAx(a), ttlVid(j), '--', sprintf('TTL %d', j), 'Color', [0.9 0.5 0.1], ...
            'HandleVisibility', 'off');
    end
end
drawnow;
panel = getframe(pfig).cdata;
[H, W, ~] = size(panel);
gPos = axG.Position;
nPos = axN.Position;
close(pfig);
xPix = @(t) round((gPos(1) + (t - sample_start) / (s1 - sample_start) * gPos(3)) * W);
yRow = max(1, round((1 - nPos(2) - nPos(4)) * H)) : min(H, round((1 - gPos(2)) * H));

% video scaled to panel width (nearest neighbour)
sc   = W / v.Width;
rIdx = round(linspace(1, v.Height, round(v.Height * sc)));
cIdx = round(linspace(1, v.Width, W));
bC   = round(roi([1 3]) * sc);
bR   = round(roi([2 4]) * sc);
vH   = numel(rIdx);
outH = 2 * floor((vH + H) / 2);
outW = 2 * floor(W / 2);

if save_mp4
    if center_on_ttl, tag = sprintf('TTL%d', ttl_num);
    else,             tag = sprintf('%.0fs', sample_start); end
    mp4File = fullfile(outputFolder, sessionDate, sprintf('%s_sample_%s.mp4', sessionDate, tag));
    vw = VideoWriter(mp4File, 'MPEG-4');
    vw.FrameRate = fps;
    vw.Quality   = 90;
    open(vw);
end
if show_live
    lfig = figure('Color', 'w', 'Name', 'sample video');
    hIm  = imshow(zeros(outH, outW, 3, 'uint8'));
    hT   = title('');
end

v.CurrentTime = sample_start;
while hasFrame(v) && v.CurrentTime < s1
    t = v.CurrentTime;
    f = readFrame(v);
    if size(f, 3) == 1, f = repmat(f, 1, 1, 3); end
    vf = f(rIdx, cIdx, :);
    vf = paintRed(vf, bR(1):bR(2), [bC(1) bC(1)+1 bC(2)-1 bC(2)]);
    vf = paintRed(vf, [bR(1) bR(1)+1 bR(2)-1 bR(2)], bC(1):bC(2));
    frm = paintRed([vf; panel], vH + yRow, xPix(t) + [0 1]);
    frm = frm(1:outH, 1:outW, :);

    if save_mp4, writeVideo(vw, frm); end
    if show_live
        if ~isvalid(lfig), show_live = false; continue; end
        hIm.CData = frm;
        hT.String = sprintf('video %.3f s  |  LOG %.3f s', t, polyval(p, t));
        drawnow limitrate;
    end
end

if save_mp4
    close(vw);
    fprintf('Saved %s\n', mp4File);
end

%% local functions
function [p, pairs, ambiguous] = alignEvents(vidSec, ttlSec, tol)
% Finds the offset where the most flicker->TTL differences cluster (robust to
% missing/extra events on either side), then refines a linear fit (offset + drift).
    cand = sort(reshape(ttlSec(:)' - vidSec(:), [], 1));
    n = numel(cand);
    cnt = zeros(n, 1);  hiIdx = zeros(n, 1);  hi = 1;
    for i = 1:n
        hi = max(hi, i);
        while hi < n && cand(hi+1) <= cand(i) + 2*tol
            hi = hi + 1;
        end
        cnt(i) = hi - i + 1;
        hiIdx(i) = hi;
    end
    [best, b] = max(cnt);
    off = median(cand(b:hiIdx(b)));
    ambiguous = best >= 3 && any(cnt(abs(cand + tol - off) > 4*tol) >= 0.8*best);

    p = [1 off];
    for it = 1:5
        pairs = matchPairs(polyval(p, vidSec), ttlSec, tol);
        if size(pairs, 1) >= 3
            pf = polyfit(vidSec(pairs(:,1)), ttlSec(pairs(:,2)), 1);
            if abs(pf(1) - 1) < 1e-3          % clock drift should be << 0.1%
                p = pf;
            else
                p = [1 median(ttlSec(pairs(:,2)) - vidSec(pairs(:,1)))];
            end
        end
    end
end

function pairs = matchPairs(predSec, ttlSec, tol)
% One-to-one nearest matching within tol.
    [e, j] = min(abs(predSec(:) - ttlSec(:)'), [], 2);
    i = find(e < tol);
    j = j(i);  e = e(i);
    [~, o] = sort(e);
    i = i(o);  j = j(o);
    [~, keep] = unique(j, 'stable');
    pairs = sortrows([i(keep) j(keep)]);
end

function img = paintRed(img, rows, cols)
% Sets the given pixels to red (out-of-range indices ignored).
    rows = rows(rows >= 1 & rows <= size(img, 1));
    cols = cols(cols >= 1 & cols <= size(img, 2));
    img(rows, cols, 1) = 255;
    img(rows, cols, 2) = 0;
    img(rows, cols, 3) = 0;
end