function [BallData, diagnostics] = alignJetBall(BallData, pcEdges, referenceEdges, referenceTimebase)
% Map JetBall receive times using explicitly paired, physically recorded TTLs.
% pcEdges: matching GetSecs times (e.g. midpoints of selected TTL write brackets).
% referenceEdges: same electrical events, in seconds relative to the chosen file.
% Pair events after selecting the correct recorded bit and polarity. Equal
% counts alone do not prove correspondence. No automatic edge matching occurs.
% For Neuropixels time, supply nidq events already remapped by TPrime, or map
% tReference afterwards. Outside the supplied anchors times are NaN.
if nargin < 4, referenceTimebase = 'nidq_seconds_from_file_start'; end
pcEdges = double(pcEdges(:));
referenceEdges = double(referenceEdges(:));
assert(numel(pcEdges) == numel(referenceEdges) && numel(pcEdges) >= 3, ...
    'JetBall:Anchors', 'Supply at least three explicitly paired TTL edges.');
assert(all(isfinite(pcEdges)) && all(isfinite(referenceEdges)) && ...
    all(diff(pcEdges) > 0) && all(diff(referenceEdges) > 0), ...
    'JetBall:AnchorOrder', 'Paired edges must be finite and strictly increasing.');
assert(isfield(BallData, 'sensors') && numel(BallData.sensors) == 2, ...
    'JetBall:Data', 'Expected BallData containing two sensor streams.');
origin = pcEdges(1);
x = pcEdges-origin;
p = polyfit(x, referenceEdges, 1);
diagnostics = struct('referenceTimebase', referenceTimebase, 'pcEdges', pcEdges, ...
    'referenceEdges', referenceEdges, 'affineSlope', p(1), ...
    'affineOffsetAtFirstAnchor', p(2), 'affineResidualSeconds', referenceEdges-polyval(p,x), ...
    'maxAnchorGapSeconds', max(diff(pcEdges)), ...
    'method', 'Piecewise linear between explicitly paired anchors; no extrapolation');
for k = 1:2
    t = double(BallData.sensors(k).tGetSecs(:));
    BallData.sensors(k).tReference = interp1(x, referenceEdges, t-origin, 'linear', NaN);
    BallData.sensors(k).referenceTimeValid = isfinite(BallData.sensors(k).tReference);
end
BallData.alignment = diagnostics;
BallData.synchronizationStatus = ['Receive timestamps mapped to ' referenceTimebase ...
    '; sensor/USB latency remains uncorrected'];
% Preserve native timing and raw counts for reprocessing.
end
