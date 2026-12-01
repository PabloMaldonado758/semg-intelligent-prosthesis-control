classdef UsbOriginalFake < handle
    % Genera el texto real, sin ACK ni protocolo JSON. No abre hardware.
    properties
        Bytes=uint8([])
        Capture
        Positions=struct('A',10,'B',-18,'C',9,'D',11,'E',121,'F',17)
        Streaming=true
        JsonOnly=false
        NextDue=0
        Clock
    end
    properties (Dependent)
        NumBytesAvailable
    end
    methods
        function self=UsbOriginalFake(capture,jsonOnly)
            self.Capture=capture; self.JsonOnly=jsonOnly; self.Clock=tic;
        end
        function count=get.NumBytesAvailable(self)
            if self.Streaming&&isempty(self.Bytes)&&toc(self.Clock)>=self.NextDue
                p=self.Positions;
                if self.JsonOnly
                    text=sprintf('{"protocol":"HANDI_USB_CONTROL_V1"}\r\n');
                else
                    text=sprintf(['Dato pulgar F: 592\r\n' ...
                        'Posicion Actual del Motor 1: %d\t Motor 2: %d\t Motor 3: %d\r\n' ...
                        'Posicion Actual del Motor 4: %d\t Motor 5: %d\t Servomotor: %d\r\n'],...
                        p.A,p.B,p.C,p.D,p.F,p.E);
                end
                self.Bytes=uint8(text); self.NextDue=toc(self.Clock)+0.03;
            end
            count=numel(self.Bytes);
        end
        function configureTerminator(~,varargin) %#ok<INUSD>
        end
        function flush(self,varargin) %#ok<INUSD>
            self.Bytes=uint8([]); self.NextDue=0;
        end
        function bytes=read(self,count,varargin) %#ok<INUSD>
            bytes=self.Bytes(1:count); self.Bytes(1:count)=[];
        end
        function writeline(self,text)
            self.Capture(text);
            if strcmp(text,'S'), return; end
            assert(~isempty(regexp(text,'^[A-F]\d+(,[A-F]\d+)*$','once')),...
                'Se intento enviar un comando no original.');
            parts=strsplit(text,',');
            for i=1:numel(parts)
                self.Positions.(parts{i}(1))=str2double(parts{i}(2:end));
            end
            self.NextDue=0;
        end
    end
end
