classdef Protocol < handle
    properties
        ballData = []
        RunCount = 0
        Fail = false
        ReturnEarly = false
    end
    methods
        function obj = run(obj)
            obj.RunCount = obj.RunCount+1;
            recorder = JetBallRecorder.active();
            if ~isempty(recorder)
                recorder.recordTTL(1,true,100,100.001,'parallelPort-Win');
                recorder.collect();
            end
            if obj.Fail
                error('JetBallTest:Stimulus','Injected stimulus failure after receiving data.');
            end
            if obj.ReturnEarly, return; end
            if ~isempty(recorder)
                recorder.recordTTL(1,false,101,101.001,'parallelPort-Win');
            end
        end
        function metadata = getProperties(obj)
            metadata = struct('allPropName',{{'ballData';'runCount'}}, ...
                'allPropVal',{{obj.ballData;obj.RunCount}});
        end
    end
end
