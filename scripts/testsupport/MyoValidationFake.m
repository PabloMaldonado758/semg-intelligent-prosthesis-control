classdef MyoValidationFake < handle
    properties
        myoData
    end
    methods
        function self=MyoValidationFake(channels,invalid)
            self.myoData=MyoValidationFakeSensor();
            self.myoData.Channels=channels; self.myoData.Invalid=invalid;
        end
        function delete(self)
            if ~isempty(self.myoData)&&isvalid(self.myoData), delete(self.myoData); end
        end
    end
end
