classdef MockMyo < handle
    properties
        emg_log
    end
    methods
        function obj=MockMyo(samples)
            obj.emg_log=samples;
        end
    end
end
