function protocol = build_capture_protocol(c)
% Calibracion inicial y cuatro tipos de ensayo con reposo previo.
assert(c.repetitions>=1 && c.repetitions==floor(c.repetitions),'Repeticiones invalidas.');
patterns={'open','close','close_then_open','open_then_close'};
kind = {'relax'}; pattern = {'relax'}; duration = c.relax_duration_s; rep = 0;
for r = 1:c.repetitions
    for j=1:numel(patterns)
        kind{end+1} = 'movement'; %#ok<AGROW>
        pattern{end+1} = patterns{j}; %#ok<AGROW>
        if contains(patterns{j},'then')
            duration(end+1) = c.pre_relax_s+c.reversal_duration_s; %#ok<AGROW>
        else
            duration(end+1) = c.pre_relax_s+c.movement_duration_s; %#ok<AGROW>
        end
        rep(end+1) = r; %#ok<AGROW>
    end
end
protocol = table(string(kind(:)),string(pattern(:)),duration(:),rep(:),...
    'VariableNames',{'kind','pattern','duration_s','repetition'});
end
