function readings=probar_usb_diagnostico(port,samples)
% Motores SIN alimentacion. Solo lee posiciones relativas y prueba S/DISARM.
% Ejemplo: probar_usb_diagnostico('COM5',20)
if nargin<2, samples=20; end
validateattributes(samples,{'numeric'},{'scalar','integer','>=',1,'<=',1000});
root=fileparts(fileparts(mfilename('fullpath')));
addpath(fullfile(root,'agent-matlab','hardware'));
link=usb_diagnostic_session(port);
cleanup=onCleanup(@() link.close()); %#ok<NASGU>
link.stop();
values=zeros(samples,7);
lastUptime=-1;
for i=1:samples
    reply=link.status();
    assert(reply.uptime_ms>=lastUptime,'El ESP32 se reinicio durante la prueba.');
    lastUptime=reply.uptime_ms;
    p=reply.positions;
    values(i,:)=[i reply.uptime_ms p.A p.B p.C p.D p.F];
    fprintf('A=%d B=%d C=%d D=%d F=%d | motores deshabilitados\n',...
        p.A,p.B,p.C,p.D,p.F);
    pause(0.2);
end
link.disarm();
readings=array2table(values,'VariableNames',{'sample','uptime_ms','A','B','C','D','F'});
folder=fullfile(root,'resultados','validacion');
if ~isfolder(folder), mkdir(folder); end
stamp=char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'));
writetable(readings,fullfile(folder,['usb_diagnostico_' stamp '.csv']));
end
