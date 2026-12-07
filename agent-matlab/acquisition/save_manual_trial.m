function row = save_manual_trial(c,root,p,k,emg,timeMyo,onsetSample,switchSample,wallStart,wallEnd)
% Guarda una toma ya revisada por el usuario; nunca se llama automaticamente.
pattern = char(p.pattern);
[samples,qc] = format_myo_trial(emg,timeMyo,p.duration_s,c.min_sample_fraction);
n = height(samples);
switch pattern
    case 'relax', first=0; second=0;
    case {'close','close_then_open'}, first=1; second=-1;
    case {'open','open_then_close'}, first=-1; second=1;
    otherwise, error('Patron desconocido.');
end
if strcmp(pattern,'close'), second=1; end
if strcmp(pattern,'open'), second=-1; end
direction = zeros(n,1);
valid = true(n,1);
margin = round(200*c.transition_margin_s);
onsetTime = NaN;
if ~strcmp(pattern,'relax')
    if isnan(onsetSample) || onsetSample<0 || onsetSample>=n
        qc.usable=false;
    else
        direction(onsetSample+1:end)=first;
        onsetTime=timeMyo(max(1,onsetSample));
        valid(max(1,onsetSample-margin+1):min(n,onsetSample+margin))=false;
    end
end
switchTime = NaN;
if ~isnan(switchSample) && switchSample>=0 && switchSample<n
    switchTime = timeMyo(max(1,switchSample));
    direction(switchSample+1:end)=second;
    valid(max(1,switchSample-margin+1):min(n,switchSample+margin))=false;
end
if contains(pattern,'then') && isnan(switchTime), qc.usable=false; end
minRatio=1.5; if isfield(c,'min_activation_ratio'), minRatio=c.min_activation_ratio; end
[qc.activation_ratio,qc.rest_rms,qc.gesture_rms]=trial_activation(emg,onsetSample);
qc.weak_gesture=~strcmp(pattern,'relax') && (isnan(qc.activation_ratio) || qc.activation_ratio<minRatio);
trialId = sprintf('trial_%03d_%s',k,pattern);
samples.trial_id = repmat(string(trialId),n,1);
samples.pattern = repmat(string(pattern),n,1);
samples.direction = direction;
samples.label_valid = valid;
samples.repetition = repmat(p.repetition,n,1);
csvPath = fullfile(root,[trialId '.csv']);
matPath = fullfile(root,[trialId '.mat']);
meta = struct('subject_id',c.subject_id,'session_id',c.session_id,...
    'dataset_split',c.dataset_split,...
    'trial_id',trialId,'pattern',pattern,'repetition',p.repetition,...
    'duration_s',p.duration_s,'direction_encoding','+1 close, -1 open, 0 relax',...
    'pre_relax_s',double(~strcmp(pattern,'relax'))*c.pre_relax_s,...
    'onset_sample',onsetSample,'onset_time_myo_s',onsetTime,...
    'switch_sample',switchSample,'switch_time_myo_s',switchTime,...
    'transition_margin_s',c.transition_margin_s,'label_source','human_instruction',...
    'arm',c.arm,'source','MyoMex','wall_start_utc',char(wallStart),...
    'wall_end_utc',char(wallEnd),'encoder_available',false,...
    'interrupted',false,'qc',qc,'notes',c.notes);
if isfield(c,'participant'), meta.participant=c.participant; end
writetable(samples,csvPath);
save(matPath,'samples','meta');
fid=fopen(fullfile(root,[trialId '.json']),'w');
assert(fid>0,'No se pudo escribir JSON.');
fprintf(fid,'%s',jsonencode(meta)); fclose(fid);
row = table(string(trialId),string(pattern),p.repetition,p.duration_s,...
    string([trialId '.csv']),string([trialId '.mat']),qc.sample_count,qc.estimated_hz,...
    qc.expected_fraction,qc.saturated_fraction,qc.usable,false,string(wallStart),...
    string(c.subject_id),string(c.dataset_split),string(c.session_id),...
    qc.activation_ratio,qc.weak_gesture,...
    'VariableNames',{'trial_id','pattern','repetition','duration_s','csv','mat',...
    'samples','estimated_hz','expected_fraction','saturated_fraction',...
    'usable','interrupted','start_utc','subject_id','dataset_split','session_id',...
    'activation_ratio','weak_gesture'});
end
