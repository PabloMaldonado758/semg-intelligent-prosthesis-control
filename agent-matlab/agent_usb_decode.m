function reply=agent_usb_decode(line)
reply=jsondecode(char(line));
assert(isstruct(reply)&&isscalar(reply)&&isfield(reply,'protocol')&&...
    strcmp(reply.protocol,'HANDI_USB_CONTROL_V1'),'Firmware USB de control no reconocido.');
for name={'id','uptime_ms','mask'}
    key=name{1};
    assert(isfield(reply,key)&&isnumeric(reply.(key))&&isscalar(reply.(key))&&...
        isfinite(reply.(key))&&reply.(key)>=0&&reply.(key)==fix(reply.(key)),...
        'Campo USB invalido: %s.',key);
end
assert(reply.id<=1000000 && reply.mask<=63 && bitand(uint8(reply.mask),16)==0,...
    'Identificador o mascara USB invalida.');
for name={'ok','armed','calibrated','shields_ok'}
    key=name{1};
    assert(isfield(reply,key)&&islogical(reply.(key))&&isscalar(reply.(key)),...
        'Campo USB invalido: %s.',key);
end
assert(isfield(reply,'command')&&ischar(reply.command)&&...
    isfield(reply,'fault')&&ischar(reply.fault)&&...
    isfield(reply,'error')&&ischar(reply.error),'Estado USB incompleto.');
assert(isfield(reply,'positions')&&isstruct(reply.positions)&&...
    isfield(reply,'limits')&&isstruct(reply.limits),'Falta feedback USB.');
maximum=[600 550 600 550 130 400]; letters='ABCDEF';
for i=1:6
    key=letters(i);
    assert(isfield(reply.positions,key),'Falta posicion %s.',key);
    value=reply.positions.(key);
    assert(isnumeric(value)&&isscalar(value)&&isfinite(value)&&...
        value==fix(value)&&abs(value)<=flintmax,'Posicion USB invalida.');
    assert(isfield(reply.limits,key)&&isequal(reply.limits.(key),...
        struct('min',0,'max',maximum(i))),'Limites de firmware inesperados.');
end
assert(reply.positions.E==0,'Firmware inesperado: el servo E debe estar deshabilitado.');
end
