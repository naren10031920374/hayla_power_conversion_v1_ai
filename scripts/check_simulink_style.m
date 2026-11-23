function report = check_simulink_style(modelName, structuralLayers)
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
end

grid = 20;
errors = strings(0,1);
warnings = strings(0,1);

allBlocks = find_system(modelName, 'Type', 'Block');
for k = 1:numel(allBlocks)
    position = get_param(allBlocks{k}, 'Position');
    isToolSizedPort = (position(3)-position(1) == 10) && ...
        (position(4)-position(2) == 10) && ...
        any(strcmp(get_param(allBlocks{k}, 'BlockType'), {'Inport', 'Outport'}));
    if any(mod(position(1:2), grid) ~= 0) || ...
            (~isToolSizedPort && any(mod(position(3:4), grid) ~= 0))
        errors(end+1) = "Off-grid block: " + allBlocks{k}; %#ok<AGROW>
    end
end

% Detect overlapping block rectangles at every model hierarchy level.
systems = [{modelName}; find_system(modelName, 'BlockType', 'SubSystem')];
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

% Every drawable line segment must be orthogonal and contain no more than one
% horizontal-vertical-horizontal routing jog. This also rejects U-shaped
% routes and horizontal direction reversals around source/destination ports.
allLines = find_system(modelName, 'FindAll', 'on', 'Type', 'line');
for k = 1:numel(allLines)
    sourcePortHandle = get_param(allLines(k), 'SrcPortHandle');
    points = reduceRoutePoints(get_param(allLines(k), 'Points'));
    if size(points, 1) < 2
        continue;
    end
    isBranchSegment = sourcePortHandle == -1;
    if sourcePortHandle ~= -1
        sourcePosition = double(get_param(sourcePortHandle, 'Position'));
        isBranchSegment = any(points(1,:) ~= sourcePosition);
    end
    deltas = diff(points, 1, 1);
    isHorizontal = deltas(:,2) == 0 & deltas(:,1) ~= 0;
    isVertical = deltas(:,1) == 0 & deltas(:,2) ~= 0;
    if any(~(isHorizontal | isVertical))
        errors(end+1) = "Non-orthogonal signal route in " ...
            + get_param(allLines(k), 'Parent'); %#ok<AGROW>
        continue;
    end
    directions = repmat('?', 1, size(deltas,1));
    directions(isHorizontal) = 'H';
    directions(isVertical) = 'V';
    legalPattern = strcmp(directions, 'H') || strcmp(directions, 'HVH');
    if isBranchSegment
        % A branch child begins at an existing trunk rather than at a block
        % source port. Its complete source-to-destination route includes the
        % parent trunk, so a local V or VH continuation is legal.
        legalPattern = legalPattern || strcmp(directions, 'V') || ...
            strcmp(directions, 'VH');
    end
    if ~legalPattern
        errors(end+1) = "Signal route exceeds one jog in " ...
            + get_param(allLines(k), 'Parent'); %#ok<AGROW>
    end
    horizontalDeltas = deltas(isHorizontal,1);
    if any(horizontalDeltas > 0) && any(horizontalDeltas < 0)
        errors(end+1) = "Signal route reverses direction in " ...
            + get_param(allLines(k), 'Parent'); %#ok<AGROW>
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

function points = reduceRoutePoints(points)
points = double(points);
if size(points,1) < 2
    return;
end
points = points([true; any(diff(points,1,1) ~= 0, 2)], :);
changed = true;
while changed && size(points,1) > 2
    first = diff(points(1:end-1,:), 1, 1);
    second = diff(points(2:end,:), 1, 1);
    collinear = (first(:,1) == 0 & second(:,1) == 0) | ...
        (first(:,2) == 0 & second(:,2) == 0);
    remove = find(collinear, 1, 'first') + 1;
    changed = ~isempty(remove);
    if changed
        points(remove,:) = [];
    end
end
end
