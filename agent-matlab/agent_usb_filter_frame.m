function transmitted=agent_usb_filter_frame(frame,c)
% Filtro de objetivos en el PC, NO deshabilitacion electrica del motor.
if strcmp(frame,'S'), transmitted='S'; return; end
assert(~isempty(regexp(frame,'^[A-F]\d+(,[A-F]\d+)*$','once')),...
    'Solo se aceptan posiciones A..F o S.');
parts=strsplit(frame,','); maximum=[600 550 600 550 130 400];
letters=cellfun(@(item) item(1),parts);
assert(numel(unique(letters))==numel(letters),'Actuador USB duplicado.');
tokens={};
for i=1:numel(parts)
    key=letters(i); number=str2double(parts{i}(2:end));
    assert(isfinite(number)&&number>=0&&number<=maximum(key-'A'+1),...
        'Objetivo USB fuera de Tabla 5.');
    if agent_actuator_enabled(c,key)
        tokens{end+1}=sprintf('%c%d',key,number); %#ok<AGROW>
    end
end
if isempty(tokens), transmitted='S'; else, transmitted=strjoin(tokens,','); end
end
