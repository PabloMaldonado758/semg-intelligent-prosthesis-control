function result=validate_myo_connection(connectFcn,setupFcn)
% Prueba temporal sEMG: no abre la protesis, no ejecuta el agente ni envia ordenes.
if nargin<1, connectFcn=@connect_myo_mex; end
if nargin<2, setupFcn=@() setup_myo_mex(dataset_config()); end
setupFcn();
mm=connectFcn();
cleanup=onCleanup(@() releaseConnection(mm)); %#ok<NASGU>
assert(isvalid(mm)&&~isempty(mm.myoData),'Myo Connect no entrego un brazalete.');
sensor=mm.myoData(1);
assert(isvalid(sensor),'Brazalete Myo no disponible.');
sensor.stopStreaming(); sensor.clearLogs();
baseline=size(sensor.emg_log,1);
sensor.startStreaming();
clock=tic; previous=baseline; progressed=false;
while toc(clock)<3
    assert(isvalid(mm)&&isvalid(sensor),'Myo desconectado durante la validacion.');
    raw=double(sensor.emg_log);
    assert(isempty(raw)||size(raw,2)==8,'Se esperaban ocho canales sEMG.');
    count=size(raw,1);
    if count>previous
        if progressed&&count-baseline>=40
            assert(all(isfinite(raw(end-39:end,:)),'all'),'Muestras sEMG no validas.');
            result=struct('channels',8,'new_samples',count-baseline,...
                'elapsed_s',toc(clock),'session_kept_open',false);
            return
        end
        progressed=true; previous=count;
    end
    pause(0.05);
end
error('Myo:NoFreshEMG',...
    'No llegaron 40 muestras nuevas de ocho canales. Revise Myo Connect, bateria y enlace del brazalete.');
end

function releaseConnection(mm)
if ~isempty(mm)&&isvalid(mm)
    try, delete(mm); catch, end
end
end
