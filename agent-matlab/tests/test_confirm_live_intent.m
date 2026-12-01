function test_confirm_live_intent()
root=fileparts(fileparts(mfilename('fullpath')));
addpath(root,fullfile(root,'analysis'),fileparts(mfilename('fullpath')));
c=time_llm_config(); c.model_mode='baseline'; c.min_confidence=0;
baseline=load(c.baseline_file);
data=readtable(fullfile(root,'dataset','P001','20261028_125439',...
    'trial_003_close.csv'));
allRaw=table2array(data(:,compose('CH%d',0:7)));
direction=0; selected=[];
for startIndex=1:40:size(allRaw,1)-39
    candidate=allRaw(startIndex:startIndex+39,:);
    [direction,~]=predict_direction_baseline(candidate,baseline);
    if direction~=0, selected=candidate; break; end
end
assert(~isempty(selected),'No se encontro una ventana de movimiento para la prueba.');
myo=MockMyo([zeros(40,8);selected]);
[ok,~]=agent_confirm_live_intent(myo,c,'',baseline,direction,40);
assert(ok,'La intencion actual debio confirmarse.');
[ok,~]=agent_confirm_live_intent(myo,c,'',baseline,-direction,40);
assert(~ok,'Una direccion distinta debe retenerse.');
[ok,~]=agent_confirm_live_intent(myo,c,'',baseline,direction,80);
assert(~ok,'Sin muestras nuevas debe retenerse.');
delete(myo);
myo=MockMyo(zeros(40,8));
fetchTimer=timer('StartDelay',0.1,...
    'TimerFcn',@(~,~) append_samples(myo,selected));
start(fetchTimer);
[ok,~]=agent_confirm_live_intent(myo,c,'',baseline,direction,40);
stop(fetchTimer); delete(fetchTimer); delete(myo);
assert(ok,'Las muestras que llegan por timer deben confirmar la intencion.');
end

function append_samples(myo,samples)
myo.emg_log=[myo.emg_log;samples];
end
