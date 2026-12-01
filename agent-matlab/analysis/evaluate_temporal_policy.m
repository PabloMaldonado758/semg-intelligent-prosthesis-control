function report = evaluate_temporal_policy(sessionFolder)
% Evaluacion exploratoria de una politica conservadora sin mover la mano.
model=load(fullfile(sessionFolder,'analysis','baseline_model.mat'));
manifest=readtable(fullfile(sessionFolder,'manifest.csv'),'TextType','string');
manifest=manifest(manifest.repetition==5,:);
rows=cell(0,6);
for j=1:height(manifest)
    t=readtable(fullfile(sessionFolder,manifest.csv(j)),'TextType','string');
    x=table2array(t(:,compose('CH%d',0:7)));
    pending=0; count=0; applied=0;
    for first=1:model.c.window_samples:size(x,1)-model.c.window_samples+1
        idx=first:first+model.c.window_samples-1;
        [candidate,confidence]=predict_direction_baseline(x(idx,:),model);
        if confidence<0.20, candidate=0; end
        if candidate==pending, count=count+1;
        else, pending=candidate; count=1; end
        if candidate==0, applied=0;
        elseif count>=3, applied=candidate;
        end
        if all(t.label_valid(idx)) && all(t.direction(idx)==t.direction(first))
            rows(end+1,:)={manifest.trial_id(j),t.direction(first),...
                candidate,applied,confidence,first}; %#ok<AGROW>
        end
    end
end
result=cell2table(rows,'VariableNames',...
    {'trial_id','truth','candidate','applied','confidence','first_sample'});
writetable(result,fullfile(sessionFolder,'analysis','temporal_policy_predictions.csv'));
truth=result.truth; applied=result.applied;
movement=truth~=0; rest=~movement;
report=struct('windows',height(result),...
    'correct_move',sum(movement & applied==truth),...
    'wrong_direction',sum(movement & applied==-truth & applied~=0),...
    'movement_hold',sum(movement & applied==0),...
    'rest_hold',sum(rest & applied==0),...
    'rest_false_move',sum(rest & applied~=0));
fid=fopen(fullfile(sessionFolder,'analysis','temporal_policy_summary.txt'),'w');
fprintf(fid,'Three consecutive votes, minimum score margin 0.20.\n');
fprintf(fid,['Windows: %d\nCorrect movement: %d\nWrong direction: %d\n' ...
    'Movement held: %d\nRest held: %d\nFalse movement during rest: %d\n'],...
    report.windows,report.correct_move,report.wrong_direction,...
    report.movement_hold,report.rest_hold,report.rest_false_move);
fclose(fid);
end
