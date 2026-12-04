% Convert all log files to .csv within a given path.
% Output files use the same name, just with .csv extension.

% path = 'Y:\Davi\Rie_pilot'; 
experimentFolder = path;
pattern = '*.txt'; 
files = dir(fullfile(path, pattern));

for k = 1:numel(files)
    inputFile = fullfile(files(k).folder, files(k).name);
    [~, name, ~] = fileparts(files(k).name);
    outputFile = fullfile(files(k).folder, [name '.csv']);

    fid = fopen(inputFile, 'r');
    if fid == -1
        continue
    end
    rawLines = textscan(fid, '%s', 'Delimiter', '\n', 'Whitespace', '');
    fclose(fid);
    rawLines = rawLines{1};

    n = numel(rawLines);
    dateStr    = cell(n,1);
    dateMs     = cell(n,1);
    commentStr = cell(n,1);

    for i = 1:n
        line = rawLines{i};
        parts = strsplit(line, ',');
        if numel(parts) < 3
            warning('Skipping malformed line %d in %s: %s', i, files(k).name, line);
            dateStr{i}    = '';
            dateMs{i}     = '';
            commentStr{i} = '';
            continue
        end
        dateStr{i} = parts{1};
        dateMs{i}  = parts{2};
        commentStr{i} = strjoin(parts(3:end), ',');
    end

    validRows = ~cellfun(@isempty, dateStr);
    dateStr    = dateStr(validRows);
    dateMs     = dateMs(validRows);
    commentStr = commentStr(validRows);

    T = table(dateStr, dateMs, commentStr, ...
        'VariableNames', {'date', 'date_ms', 'comment'});

    writetable(T, outputFile);

    fprintf('Wrote %d rows to %s\n', height(T), outputFile);
end