function logTable = run_continuous_simulator(trialCsv,sessionFolder)
% Reproduce sEMG de un ensayo contra el simulador con control incremental.
% Nunca envia comandos al hardware fisico.
root=fileparts(fileparts(mfilename('fullpath'))); addpath(root);
model=load(fullfile(sessionFolder,'analysis','baseline_model.mat'));
t=readtable(trialCsv,'TextType','string');
x=table2array(t(:,compose('CH%d',0:7)));
cfg=time_llm_config(); endpoint=cfg.endpoint;
webread([endpoint '/api/state']); % falla temprano si no hay simulador
cleanup=onCleanup(@() safe_stop(endpoint));
stepSamples=model.c.window_samples; dt=stepSamples/model.c.fs;
speed=0.35; minConfidence=0.10;
previous=0; pending=0; count=0;
rows=cell(floor(size(x,1)/stepSamples),7); used=0;
for first=1:stepSamples:size(x,1)-stepSamples+1
    tick=tic; idx=first:first+stepSamples-1;
    [candidate,confidence]=predict_direction_baseline(x(idx,:),model);
    if confidence<minConfidence, candidate=0; end
    if candidate==pending, count=count+1; else, pending=candidate; count=1; end
    direction=previous;
    if candidate==0, direction=0;
    elseif count>=2, direction=candidate;
    end
    state=webread([endpoint '/api/state']);
    frame=plan_continuous_step(direction,state,dt,speed);
    if ~strcmp(frame,'S') || previous~=0
        webwrite([endpoint '/api/command'],struct('command',frame),...
            weboptions('MediaType','application/json'));
    end
    used=used+1;
    rows(used,:)={used,t.time_myo_s(idx(1)),t.direction(idx(1)),...
        candidate,direction,confidence,string(frame)};
    previous=direction;
    pause(max(0,dt-toc(tick)));
end
safe_stop(endpoint);
logTable=cell2table(rows(1:used,:),'VariableNames',...
    {'cycle','time_myo_s','instruction_label','model_candidate',...
    'applied_direction','confidence','frame'});
out=fullfile(sessionFolder,'analysis','simulator_replay.csv');
writetable(logTable,out);
end

function safe_stop(endpoint)
try
    webwrite([endpoint '/api/command'],struct('command','S'),...
        weboptions('MediaType','application/json'));
catch
end
end
