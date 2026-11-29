function report = check_simulink_style(modelName, structuralLayers, excludedRoots)
%CHECK_SIMULINK_STYLE Enforce objective generated-model readability rules.
%
% report = check_simulink_style(modelName, structuralLayers)
%
% structuralLayers is a cell array of model or subsystem paths that may
% contain structural subsystems and routing/port blocks, but not primitive
% mathematical implementation blocks.

arguments
    modelName (1,:) char
    structuralLayers cell
    excludedRoots cell = {}
end

errors = strings(0,1);
warnings = strings(0,1);

% Detect overlapping block rectangles at every model hierarchy level.
systems = [{modelName}; find_system(modelName, 'BlockType', 'SubSystem')];
systems = systems(~isExcludedDescendant(systems, excludedRoots));
for s = 1:numel(systems)
    children = find_system(systems{s}, 'SearchDepth', 1, 'Type', 'Block');
    children(strcmp(children, systems{s})) = [];
    for a = 1:numel(children)
        rectA = get_param(children{a}, 'Position');
        for b = a+1:numel(children)
            rectB = get_param(children{b}, 'Position');
            if rectanglesOverlap(rectA, rectB)
                errors(end+1) = "Overlapping blocks: " + children{a} ...
                    + " and " + children{b}; %#ok<AGROW>
            end
        end
    end

    if numel(children) > 20 && ~any(strcmp(systems{s}, structuralLayers))
        warnings(end+1) = "Leaf exceeds 20 blocks: " + systems{s}; %#ok<AGROW>
    end

    bounds = diagramBounds(children);
    if ~isempty(bounds) && (bounds(3)-bounds(1) > 1600 || ...
            bounds(4)-bounds(2) > 900)
        warnings(end+1) = "Canvas exceeds 1600x900: " + systems{s}; %#ok<AGROW>
    end
end

% Structural layers may contain only subsystems, ports, and routing/interface
% blocks. This prevents primitive equations from leaking into architecture
% views.
allowedStructuralTypes = { ...
    'SubSystem', 'Inport', 'Outport', 'Terminator', 'Ground', ...
    'BusCreator', 'BusSelector', 'Goto', 'From'};
for s = 1:numel(structuralLayers)
    blocks = find_system(structuralLayers{s}, 'SearchDepth', 1, 'Type', 'Block');
    blocks(strcmp(blocks, structuralLayers{s})) = [];
    for k = 1:numel(blocks)
        blockType = get_param(blocks{k}, 'BlockType');
        if ~any(strcmp(blockType, allowedStructuralTypes))
            errors(end+1) = "Primitive block in structural layer: " ...
                + blocks{k} + " (" + blockType + ")"; %#ok<AGROW>
        end
    end
    subsystemCount = numel(find_system(structuralLayers{s}, ...
        'SearchDepth', 1, 'BlockType', 'SubSystem'));
    if subsystemCount > 7
        warnings(end+1) = "Structural layer exceeds seven subsystems: " ...
            + structuralLayers{s}; %#ok<AGROW>
    end
end

% Ordinary signal-flow Goto blocks must be local.
gotoBlocks = find_system(modelName, 'BlockType', 'Goto');
for k = 1:numel(gotoBlocks)
    if ~strcmp(get_param(gotoBlocks{k}, 'TagVisibility'), 'local')
        errors(end+1) = "Nonlocal Goto block: " + gotoBlocks{k}; %#ok<AGROW>
    end
end

% Structural subsystem connections must be named and visibly traceable.
for s = 1:numel(structuralLayers)
    lines = find_system(structuralLayers{s}, 'FindAll', 'on', ...
        'SearchDepth', 1, 'Type', 'line');
    for k = 1:numel(lines)
        if get_param(lines(k), 'SrcPortHandle') == -1
            continue;
        end
        srcBlock = get_param(lines(k), 'SrcBlockHandle');
        dstBlocks = get_param(lines(k), 'DstBlockHandle');
        touchesSubsystem = isSubsystemHandle(srcBlock) || ...
            any(arrayfun(@isSubsystemHandle, dstBlocks(dstBlocks ~= -1)));
        if touchesSubsystem && isempty(strtrim(get_param(lines(k), 'Name')))
            errors(end+1) = "Unnamed structural connection in " ...
                + structuralLayers{s}; %#ok<AGROW>
        end

        children = get_param(lines(k), 'LineChildren');
        if numel(children) > 2
            errors(end+1) = "Branch point has more than two children in " ...
                + structuralLayers{s}; %#ok<AGROW>
        end
    end
end

% Connectivity is checked from the saved Simulink graph. Pixel proximity is
% never treated as a connection. A line branch is valid only when it ends at a
% destination port or continues to at least one child branch.
allLines = find_system(modelName, 'FindAll', 'on', 'Type', 'line');
allLines = allLines(~isExcludedDescendant(allLines, excludedRoots));
for k = 1:numel(allLines)
    source = get_param(allLines(k), 'SrcPortHandle');
    destinations = get_param(allLines(k), 'DstPortHandle');
    children = get_param(allLines(k), 'LineChildren');
    if (isempty(destinations) || all(destinations == -1)) && isempty(children)
        errors(end+1) = "Dangling line leaf in " ...
            + get_param(allLines(k), 'Parent'); %#ok<AGROW>
    end
    if source == -1 && get_param(allLines(k), 'LineParent') == -1
        errors(end+1) = "Source-less root line in " ...
            + get_param(allLines(k), 'Parent'); %#ok<AGROW>
    end
    crossedBlock = firstCrossedBlock(allLines(k));
    if strlength(crossedBlock) > 0
        errors(end+1) = "Signal route crosses unrelated block: " ...
            + crossedBlock; %#ok<AGROW>
    end
end

% Model boundary ports are required interfaces. Their internal signal side
% must be connected, otherwise the model can appear wired while silently
% dropping a command or result.
interfaceBlocks = [find_system(modelName, 'BlockType', 'Inport'); ...
    find_system(modelName, 'BlockType', 'Outport')];
interfaceBlocks = interfaceBlocks(~isExcludedDescendant( ...
    interfaceBlocks, excludedRoots));
for k = 1:numel(interfaceBlocks)
    handles = get_param(interfaceBlocks{k}, 'PortHandles');
    if strcmp(get_param(interfaceBlocks{k}, 'BlockType'), 'Inport')
        required = handles.Outport;
    else
        required = handles.Inport;
    end
    if any(arrayfun(@(port) get_param(port, 'Line') == -1, required))
        errors(end+1) = "Unconnected interface block: " ...
            + interfaceBlocks{k}; %#ok<AGROW>
    end
end

if ~strcmp(get_param(modelName, 'SignalLogging'), 'on')
    errors(end+1) = "Model signal logging is disabled.";
end
requiredCallbacks = {'PostLoadFcn', 'InitFcn', 'StopFcn'};
for k = 1:numel(requiredCallbacks)
    if isempty(get_param(modelName, requiredCallbacks{k}))
        errors(end+1) = "Missing callback: " + requiredCallbacks{k}; %#ok<AGROW>
    end
end

report = struct();
report.errors = cellstr(errors);
report.warnings = cellstr(warnings);
report.errorCount = numel(errors);
report.warningCount = numel(warnings);

for k = 1:numel(warnings)
    fprintf('STYLE_WARNING=%s\n', warnings(k));
end

if ~isempty(errors)
    message = strjoin(cellstr(errors), newline);
    error('SimulinkStyle:Violation', ...
        'Objective Simulink style violations:\n%s', message);
end

fprintf('SIMULINK_STYLE_CHECK_OK\n');
fprintf('STYLE_WARNINGS=%d\n', report.warningCount);
end

function tf = rectanglesOverlap(a, b)
tf = a(1) < b(3) && a(3) > b(1) && a(2) < b(4) && a(4) > b(2);
end

function bounds = diagramBounds(blocks)
if isempty(blocks)
    bounds = [];
    return;
end
positions = cell2mat(cellfun(@(b) get_param(b, 'Position'), ...
    blocks, 'UniformOutput', false));
bounds = [min(positions(:,1)) min(positions(:,2)) ...
    max(positions(:,3)) max(positions(:,4))];
end

function tf = isSubsystemHandle(handle)
tf = handle ~= -1 && strcmp(get_param(handle, 'BlockType'), 'SubSystem');
end

function crossed = firstCrossedBlock(lineHandle)
crossed = "";
parent = get_param(lineHandle, 'Parent');
points = double(get_param(lineHandle, 'Points'));
if size(points,1) < 2
    return;
end
destinations = get_param(lineHandle, 'DstBlockHandle');
connected = [get_param(lineHandle, 'SrcBlockHandle'); destinations(:)];
connected = connected(connected ~= -1);
blocks = find_system(parent, 'SearchDepth', 1, 'Type', 'Block');
blocks(strcmp(blocks, parent)) = [];
for b = 1:numel(blocks)
    blockHandle = getSimulinkBlockHandle(blocks{b});
    if any(connected == blockHandle)
        continue;
    end
    rectangle = double(get_param(blocks{b}, 'Position'));
    for p = 1:size(points,1)-1
        if segmentEntersRectangle(points(p,:), points(p+1,:), rectangle)
            crossed = string(blocks{b});
            return;
        end
    end
end
end

function tf = segmentEntersRectangle(a, b, rectangle)
% Require entry into the rectangle interior; touching an edge is legal.
left = rectangle(1) + 1;
top = rectangle(2) + 1;
right = rectangle(3) - 1;
bottom = rectangle(4) - 1;
if a(2) == b(2)
    x1 = min(a(1), b(1));
    x2 = max(a(1), b(1));
    tf = a(2) > top && a(2) < bottom && x2 > left && x1 < right;
elseif a(1) == b(1)
    y1 = min(a(2), b(2));
    y2 = max(a(2), b(2));
    tf = a(1) > left && a(1) < right && y2 > top && y1 < bottom;
else
    % Auto Arrange should create orthogonal segments. Treat a diagonal whose
    % bounding box enters a block as an objective collision.
    tf = max(a(1), b(1)) > left && min(a(1), b(1)) < right && ...
        max(a(2), b(2)) > top && min(a(2), b(2)) < bottom;
end
end

function excluded = isExcludedDescendant(paths, roots)
excluded = false(size(paths));
if isnumeric(paths)
    for k = 1:numel(paths)
        parent = get_param(paths(k), 'Parent');
        excluded(k) = any(cellfun(@(root) strcmp(parent, root) || ...
            startsWith(parent, [root '/']), roots));
    end
else
    for k = 1:numel(roots)
        excluded = excluded | strcmp(paths, roots{k}) | ...
            startsWith(paths, [roots{k} '/']);
    end
end
end
