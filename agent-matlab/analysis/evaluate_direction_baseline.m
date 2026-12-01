function report = evaluate_direction_baseline(sessionFolder)
% Baseline reproducible por ventanas; repeticiones 1-4 entrenan, 5 prueba.
manifest=readtable(fullfile(sessionFolder,'manifest.csv'),'TextType','string');
out=fullfile(sessionFolder,'analysis'); if ~isfolder(out), mkdir(out); end
c=time_llm_config();
c.zc_threshold=0.02; c.ssc_threshold=0.02; % MyoMex normaliza sEMG a [-1,1]
X=zeros(0,40); Y=zeros(0,1); trial=strings(0,1); rep=zeros(0,1);
for k=1:height(manifest)
    if ~manifest.usable(k), continue; end
    t=readtable(fullfile(sessionFolder,manifest.csv(k)),'TextType','string');
    signal=table2array(t(:,compose('CH%d',0:7)));
    for first=1:c.window_samples:size(signal,1)-c.window_samples+1
        idx=first:first+c.window_samples-1;
        if ~all(t.label_valid(idx)) || any(t.direction(idx)~=t.direction(first))
            continue
        end
        X(end+1,:)=emg_features(signal(idx,:),c); %#ok<AGROW>
        Y(end+1,1)=t.direction(first); %#ok<AGROW>
        trial(end+1,1)=manifest.trial_id(k); %#ok<AGROW>
        rep(end+1,1)=manifest.repetition(k); %#ok<AGROW>
    end
end
% Una sola captura relax: se divide por tiempo, no es prueba independiente.
% El reposo de las tomas de movimiento sigue la particion de su repeticion.
% Solo la calibracion inicial (rep=0) se divide por tiempo.
relaxIdx=find(Y==0 & rep==0); mid=floor(numel(relaxIdx)/2);
isTrain=(rep>=1 & rep<=4); isTest=(rep==5);
isTrain(relaxIdx(1:mid))=true;
isTest(relaxIdx(mid+1:end))=true;
assert(~any(isTrain & isTest),'Particion de entrenamiento y prueba solapada.');
assert(all(ismember([-1;0;1],unique(Y(isTrain)))),'Faltan clases de entrenamiento.');
assert(any(isTest),'No hay ventanas de prueba.');
X=log1p(max(X,0));
mu=mean(X(isTrain,:),1); scale=std(X(isTrain,:),0,1); scale(scale<1e-8)=1;
Z=(X-mu)./scale;
classes=[-1,0,1]; center=zeros(3,size(Z,2));
for j=1:3, center(j,:)=mean(Z(isTrain & Y==classes(j),:),1); end
variance=var(Z(isTrain,:),0,1); variance=max(variance,0.05);
dist=zeros(sum(isTest),3); zTest=Z(isTest,:);
for j=1:3
    dist(:,j)=sum((zTest-center(j,:)).^2./variance,2);
end
[~,idx]=min(dist,[],2); prediction=reshape(classes(idx),[],1); truth=Y(isTest);
confusion=zeros(3,3);
for a=1:3
    for b=1:3, confusion(a,b)=sum(truth==classes(a) & prediction==classes(b)); end
end
movementMask=truth~=0;
report=struct();
report.train_windows=sum(isTrain); report.test_windows=sum(isTest);
report.movement_test_windows=sum(movementMask);
report.movement_accuracy=mean(prediction(movementMask)==truth(movementMask));
report.all_window_accuracy=mean(prediction==truth);
report.relax_test_same_trial=true;
report.classes=classes; report.confusion=confusion;
confusionTable=array2table(confusion,'VariableNames',{'pred_open','pred_relax','pred_close'},...
    'RowNames',{'true_open','true_relax','true_close'});
writetable(confusionTable,fullfile(out,'baseline_confusion.csv'),'WriteRowNames',true);
predictionTable=table(trial(isTest),rep(isTest),truth,prediction,...
    'VariableNames',{'trial_id','repetition','truth','prediction'});
writetable(predictionTable,fullfile(out,'baseline_predictions.csv'));
save(fullfile(out,'baseline_model.mat'),'mu','scale','center','variance','classes','c','report');
fid=fopen(fullfile(out,'baseline_summary.txt'),'w');
fprintf(fid,'Train windows: %d\nTest windows: %d\nMovement accuracy: %.4f\nAll-window accuracy: %.4f\nRelax test uses same trial: true\n',...
    report.train_windows,report.test_windows,report.movement_accuracy,report.all_window_accuracy);
fclose(fid);
end
