function [sample,pending]=agent_usb_parse_line(line,pending,tick)
% USB original: cuentas CRUDAS getCount(), E=consigna sin encoder.
sample=[]; line=strtrim(char(line));
if any(contains(string(line),["rst:" "ESP-ROM" "boot:"]))
    pending=[]; return
end
first=regexp(line,['^Posicion Actual del Motor 1:\s*([+-]?\d+)\s+' ...
    'Motor 2:\s*([+-]?\d+)\s+Motor 3:\s*([+-]?\d+)\s*$'],'tokens','once');
second=regexp(line,['^Posicion Actual del Motor 4:\s*([+-]?\d+)\s+' ...
    'Motor 5:\s*([+-]?\d+)\s+Servomotor:\s*([+-]?\d+)\s*$'],'tokens','once');
if ~isempty(first)
    values=str2double(first);
    if all(isfinite(values)&abs(values)<=flintmax)
        pending=struct('values',values,'tick',tick);
    else, pending=[]; end
elseif ~isempty(second)
    values=str2double(second);
    if ~isempty(pending)&&tick>=pending.tick&&tick-pending.tick<=1.5&&...
            all(isfinite(values)&abs(values)<=flintmax)
        v=[pending.values values];
        sample=struct('A',v(1),'B',v(2),'C',v(3),'D',v(4),'F',v(5),'E',v(6));
    end
    pending=[];
elseif isempty(line)||startsWith(line,'Posicion Actual del Motor')||contains(line,char(1))
    pending=[];
end
end
