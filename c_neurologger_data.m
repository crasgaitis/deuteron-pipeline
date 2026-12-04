%% load setup

addpath('Y:\Davi\Deuteron_Neurologger\code\BlockFormatScript_v1_2\BlockFormatScript_v1_2')
addpath('Y:\Davi\Deuteron_Neurologger\code\ExampleNeuralExtraction\NeuralExtractionCode')

baseCodePath = 'Y:\Davi\Deuteron_Neurologger\code\BlockFormatScript_v1_2\BlockFormatScript_v1_2';
addpath(fullfile(baseCodePath, 'EventParserFunctions'));

%% run
% experimentFolder = 'Y:\Davi\Rie_pilot';

toolboxFolder = 'Y:\Davi\Deuteron_Neurologger\code\BlockFormatScript_v1_2\BlockFormatScript_v1_2';
eventDll = 'Event_File_Reader_9_2.dll';
dllPath = fullfile(toolboxFolder, eventDll); % loaded by utils.getAllData if needed

neurologgerFolder = fullfile(experimentFolder, 'Data', 'Neurologger');
outputFolder = fullfile(experimentFolder, 'output_files');

% find session dates
sessionDirs = dir(neurologgerFolder);
sessionDirs = sessionDirs([sessionDirs.isdir] & ~ismember({sessionDirs.name}, {'.', '..'}));

% get log files
logFiles = dir(fullfile(experimentFolder, 'LOG_*.csv'));

%% process each date
for s = 1:numel(sessionDirs)
    sessionDate = sessionDirs(s).name;   % '09132026'
    fprintf('Processing session %s...\n', sessionDate);

    sessionDateNum = datetime(sessionDate, 'InputFormat', 'MMddyyyy');

    % match LOG file(s) for this date and extract TTL events
    matchedLogs = {};
    for L = 1:numel(logFiles)
        logDate = parseLogFilenameDate(logFiles(L).name);
        if ~isempty(logDate) && logDate == sessionDateNum
            matchedLogs{end+1} = fullfile(logFiles(L).folder, logFiles(L).name); 
        end
    end

    if isempty(matchedLogs)
        warning('No LOG file found for session %s, events will be empty.', sessionDate);
        events = struct('timestamp', {}, 'ch', {}, 'state', {}, 'port', {});
    else
        events = struct('timestamp', {}, 'ch', {}, 'state', {}, 'port', {});
        for L = 1:numel(matchedLogs)
            events = [events, extractDigitalInputEvents(matchedLogs{L})];
        end
    end

    % raw neurologger data
    rawFolder = fullfile(neurologgerFolder, sessionDate, 'raw_files');
    files = dir(fullfile(rawFolder, 'NEUR*.DF1'));
    fileNums = cellfun(@(x) sscanf(x, 'NEUR%d.DF1'), {files.name}, 'UniformOutput', true);
    [~, sortIdx] = sort(fileNums);
    sortedFiles = files(sortIdx);

    % per-file accumulators (temporary, collapsed below)
    neuralDataRaw        = struct('data', {}, 'timestamps', {});
    audioDataRaw         = struct('data', {}, 'timestamps', {});
    AccelerometerDataAll = [];
    GyroscopeDataAll     = [];
    MagnetometerDataAll  = [];

    for i = 1:numel(sortedFiles)
        fileName = sortedFiles(i).name;

        [neuralData, neuralTimestamps, audioData, audioTimestamps, ...
         AccelerometerData, GyroscopeData, MagnetometerData] = utils.getAllData(rawFolder, fileName);

        if ~isempty(neuralData)
            neuralDataRaw(end+1) = struct('data', neuralData, 'timestamps', neuralTimestamps); 
        end
        if ~isempty(audioData)
            audioDataRaw(end+1) = struct('data', audioData, 'timestamps', audioTimestamps);
        end
        if ~isempty(AccelerometerData)
            AccelerometerDataAll = [AccelerometerDataAll; AccelerometerData];
        end
        if ~isempty(GyroscopeData)
            GyroscopeDataAll = [GyroscopeDataAll; GyroscopeData]; 
        end
        if ~isempty(MagnetometerData)
            MagnetometerDataAll = [MagnetometerDataAll; MagnetometerData]; 
        end
    end

    % collapse neural/audio across files into one continuous block, then
    % transpose so time runs along rows (samples x channels), matching
    % the accel/gyro/mag orientation below
    % (neural: 16 channels x samples, same timepoint across channels -> horzcat along time)
    if isempty(neuralDataRaw)
        neuralDataAll = struct('data', [], 'timestamps', []);
    else
        neuralDataAll = struct('data', horzcat(neuralDataRaw.data)', ...
                                'timestamps', horzcat(neuralDataRaw.timestamps)');
    end
    if isempty(audioDataRaw)
        audioDataAll = struct('data', [], 'timestamps', []);
    else
        audioDataAll = struct('data', horzcat(audioDataRaw.data)', ...
                               'timestamps', horzcat(audioDataRaw.timestamps)');
    end

    % collapse accel/gyro/mag across files into one continuous block
    % (force each field to a column vector first -- some files can return
    % row vs. column orientation inconsistently, which breaks vertcat)
    if isempty(AccelerometerDataAll)
        AccelerometerDataAll = struct('X', [], 'Y', [], 'Z', [], 'timestamps', []);
    else
        AccelerometerDataAll = struct('X', collapseCol(AccelerometerDataAll, 'X'), ...
                                       'Y', collapseCol(AccelerometerDataAll, 'Y'), ...
                                       'Z', collapseCol(AccelerometerDataAll, 'Z'), ...
                                       'timestamps', collapseCol(AccelerometerDataAll, 'timestamps'));
    end
    if isempty(GyroscopeDataAll)
        GyroscopeDataAll = struct('X', [], 'Y', [], 'Z', [], 'timestamps', []);
    else
        GyroscopeDataAll = struct('X', collapseCol(GyroscopeDataAll, 'X'), ...
                                   'Y', collapseCol(GyroscopeDataAll, 'Y'), ...
                                   'Z', collapseCol(GyroscopeDataAll, 'Z'), ...
                                   'timestamps', collapseCol(GyroscopeDataAll, 'timestamps'));
    end
    if isempty(MagnetometerDataAll)
        MagnetometerDataAll = struct('X', [], 'Y', [], 'Z', [], 'timestamps', []);
    else
        MagnetometerDataAll = struct('X', collapseCol(MagnetometerDataAll, 'X'), ...
                                      'Y', collapseCol(MagnetometerDataAll, 'Y'), ...
                                      'Z', collapseCol(MagnetometerDataAll, 'Z'), ...
                                      'timestamps', collapseCol(MagnetometerDataAll, 'timestamps'));
    end

    % save
    sessionOutFolder = fullfile(outputFolder, sessionDate);
    if ~exist(sessionOutFolder, 'dir')
        mkdir(sessionOutFolder);
    end

    save(fullfile(sessionOutFolder, [sessionDate '.mat']), ...
        'neuralDataAll', 'audioDataAll', ...
        'AccelerometerDataAll', 'GyroscopeDataAll', 'MagnetometerDataAll', ...
        'events', '-v7.3');

    fprintf('  Saved %s (%d TTL events, %d raw files)\n', ...
        fullfile(sessionOutFolder, [sessionDate '.mat']), numel(events), numel(sortedFiles));
end


%  Local functions
function v = collapseCol(structArray, fieldName)
% Concatenates fieldName across every element of structArray into one
% column vector, forcing each element's value to a column first so
% row-vs-column inconsistencies across files (or empty elements) don't
% break vertcat.
    vals = {structArray.(fieldName)};
    vals = cellfun(@(x) x(:), vals, 'UniformOutput', false);
    v = vertcat(vals{:});
end

function d = parseLogFilenameDate(filename)
% Extracts the date from a LOG filename like:
%   LOG_Subject001_13_Sep_2026_15_11_03.csv
% Returns a datetime (day-level, no time) or [] if no match.
    tok = regexp(filename, '_(\d{1,2})_([A-Za-z]{3})_(\d{4})_', 'tokens', 'once');
    if isempty(tok)
        d = [];
        return
    end
    dateStr = sprintf('%s-%s-%s', tok{1}, tok{2}, tok{3});
    try
        d = datetime(dateStr, 'InputFormat', 'd-MMM-yyyy');
    catch
        d = [];
    end
end

function events = extractDigitalInputEvents(logFile)
% Reads a LOG_*.csv file (cols: date, date_ms, comment) and extracts:
%   - rows containing "Digital input" as TTL events, pulling out
%     timestamp (date_ms), ch, state, and port from the comment text
%   - rows containing "record pressed" (any case) as recording-start
%     events (ch/state/port all set to 'start')
%   - rows containing "stop recording" (any case) as recording-stop
%     events (ch/state/port all set to 'stop')
    opts = detectImportOptions(logFile, 'Delimiter', ',');
    opts.VariableNamingRule = 'preserve';
    opts.VariableNames(1:3) = {'date', 'date_ms', 'comment'};
    opts = setvartype(opts, 'comment', 'string');
    T = readtable(logFile, opts);

    isTTL   = contains(T.comment, 'Digital input');
    isStart = contains(T.comment, 'record pressed', 'IgnoreCase', true);
    isStop  = contains(T.comment, 'stop recording', 'IgnoreCase', true);

    ttlRows = T(isTTL, :);
    n = height(ttlRows);

    timestamp = nan(n, 1);
    ch        = nan(n, 1);
    state     = nan(n, 1);
    port      = strings(n, 1);

    tok = regexp(ttlRows.comment, 'ch=(\d+)\s+state=(\d+)\s+port\s*=\s*(\d+)', 'tokens');

    for i = 1:n
        timestamp(i) = ttlRows.date_ms(i);
        if ~isempty(tok{i})
            ch(i)    = str2double(tok{i}{1}{1});
            state(i) = str2double(tok{i}{1}{2});
            port(i)  = string(tok{i}{1}{3});
        else
            warning('Could not parse Digital input fields in row %d of %s', i, logFile);
        end
    end

    events = struct('timestamp', num2cell(timestamp), 'ch', num2cell(ch), ...
        'state', num2cell(state), 'port', cellstr(port));

    % recording start/stop events
    startRows = T(isStart, :);
    for i = 1:height(startRows)
        events(end+1).timestamp = startRows.date_ms(i); %#ok<AGROW>
        events(end).ch = 'start'; events(end).state = 'start'; events(end).port = 'start';
    end

    stopRows = T(isStop, :);
    for i = 1:height(stopRows)
        events(end+1).timestamp = stopRows.date_ms(i); %#ok<AGROW>
        events(end).ch = 'stop'; events(end).state = 'stop'; events(end).port = 'stop';
    end

    % sort chronologically and return as row vector
    [~, sortIdx] = sort([events.timestamp]);
    events = reshape(events(sortIdx), 1, []);
end