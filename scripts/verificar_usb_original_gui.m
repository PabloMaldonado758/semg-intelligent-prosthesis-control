function verificar_usb_original_gui()
% Solo interfaz: no abrir COM ni habilitar salida fisica.
root=fileparts(fileparts(mfilename('fullpath'))); addpath(root,fullfile(root,'agent-matlab'));
support=fullfile(root,'scripts','testsupport'); addpath(support);
pathCleanup=onCleanup(@() rmpath(support)); %#ok<NASGU>
fprintf('USB_GUI_TEST: creando interfaz sin inicializar Python.\n');
fig=start_integrated_gui();
cleanup=onCleanup(@() closeIfValid(fig)); %#ok<NASGU>
fig.Visible='off';
for key='ABCDEF'
    box=findall(fig,'Tag',['hardwareFinger' key]);
    assert(numel(box)==1 && ~box.Value);
end
buttons=findall(fig,'Type','uibutton'); labels=string({buttons.Text});
assert(any(strcmp(labels,'Ver feedback original')));
assert(~any(strcmp(labels,'Referencia abierta USB')));
assert(any(strcmp(labels,'Cerrar USB')));
% Ejecutar los botones reales con puerto simulado y confirmacion de prueba.
setappdata(fig,'UsbSerialFactory',@fakeFactory);
setappdata(fig,'UsbConfirmConnection',@() 'Conectar');
transport=findall(fig,'Tag','hardwareTransport'); transport.Value='serial';
address=findall(fig,'Tag','hardwareAddress'); address.Value='FAKE';
button=findall(fig,'Tag','usbConnect'); callback=button.ButtonPushedFcn; callback(button,[]);
message=findall(fig,'Tag','serverStatus');
assert(contains(message.Text,'USB conectado (FAKE)')&&contains(message.Text,'B=-18'),...
    'El resultado no aparece en la pestana Servidor y contexto.');
assert(strcmp(button.Enable,'on'),'El boton no se recupero al terminar.');
button=findall(fig,'Tag','usbRead'); callback=button.ButtonPushedFcn; callback(button,[]);
assert(contains(message.Text,'Feedback USB:')&&contains(message.Text,'E objetivo=121'));
button=findall(fig,'Tag','usbDisconnect'); callback=button.ButtonPushedFcn; callback(button,[]);
assert(contains(message.Text,'USB cerrado'));
close(fig);
fprintf('USB_ORIGINAL_GUI_OK: callbacks conectar/leer/cerrar y resultado visible, sin hardware.\n');
    function device=fakeFactory(varargin) %#ok<INUSD>
        device=UsbOriginalFake(@noWrite,false);
    end
    function noWrite(~)
        error('La prueba pasiva de botones no debe transmitir comandos.');
    end
end
function closeIfValid(fig)
if isvalid(fig), close(fig); end
end
