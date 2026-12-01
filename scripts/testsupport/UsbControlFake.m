classdef UsbControlFake < handle
    % Puerto simulado exclusivo de pruebas; nunca accede a un COM.
    properties
        Lines={}
        Capture
        State
    end
    properties (Dependent)
        NumBytesAvailable
    end
    methods
        function self=UsbControlFake(capture,legacy)
            self.Capture=capture;
            c=time_llm_config(); limits=struct(); positions=struct();
            for key='ABCDEF'
                bound=c.hardware_limits.(key);
                limits.(key)=struct('min',bound(1),'max',bound(2));
                positions.(key)=0;
            end
            self.State=struct('protocol','HANDI_USB_CONTROL_V1','id',0,...
                'command','TELEMETRY','ok',true,'error','','fault','',...
                'armed',false,'calibrated',true,'shields_ok',true,'mask',0,...
                'uptime_ms',100,'positions',positions,'limits',limits);
            self.State.positions.B=-18; % eje deshabilitado, feedback sin recortar
            if legacy, self.Lines={'Posicion Actual del Motor 1: 0'};
            else, self.Lines={jsonencode(self.State)}; end
        end
        function count=get.NumBytesAvailable(self)
            count=numel(self.Lines);
        end
        function configureTerminator(~,varargin) %#ok<INUSD>
        end
        function line=readline(self)
            line=string(self.Lines{1}); self.Lines(1)=[];
        end
        function writeline(self,text)
            self.Capture(text);
            parts=strsplit(text,' '); command=parts{1};
            self.State.id=str2double(parts{2});
            self.State.command=command;
            self.State.uptime_ms=self.State.uptime_ms+10;
            switch command
                case 'DISARM', self.State.armed=false;
                case 'MASK', self.State.mask=str2double(parts{3}); self.State.armed=false;
                case 'ARM', self.State.armed=true;
                case 'ZERO', self.State.calibrated=true;
                case 'MOVE'
                    values=sscanf(parts{3},'A%d,B%d,C%d,D%d,E%d,F%d');
                    for i=1:6
                        if bitget(uint8(self.State.mask),i)
                            self.State.positions.(char('A'+i-1))=values(i);
                        end
                    end
            end
            self.Lines{end+1}=jsonencode(self.State);
        end
    end
end
