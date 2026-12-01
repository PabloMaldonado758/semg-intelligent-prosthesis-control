classdef MyoValidationFakeSensor < handle
    properties
        Count=0
        Channels=8
        Streaming=false
        Invalid=false
    end
    properties (Dependent)
        emg_log
    end
    methods
        function raw=get.emg_log(self)
            if self.Streaming, self.Count=self.Count+20; end
            raw=zeros(self.Count,self.Channels);
            if self.Invalid&&self.Count>0, raw(end,1)=NaN; end
        end
        function stopStreaming(self), self.Streaming=false; end
        function startStreaming(self), self.Streaming=true; end
        function clearLogs(self), self.Count=0; end
    end
end
