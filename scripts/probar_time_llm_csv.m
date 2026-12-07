function report=probar_time_llm_csv(csvPath)
% Prueba del clasificador Time-LLM con CSV y simulador. Nunca habilita salida fisica.
root=fileparts(fileparts(mfilename('fullpath')));
agent=fullfile(root,'agent-matlab');
addpath(agent,fullfile(agent,'analysis'),fullfile(agent,'acquisition'));
c=time_llm_config();
if nargin>=1 && ~isempty(csvPath), c.csv_file=char(csvPath); end
assert(isfile(c.csv_file),'Falta el CSV: %s',c.csv_file);
assert(isfile(c.model_file),'Falta el checkpoint Time-LLM: %s',c.model_file);
c.source='csv'; c.target='simulator'; c.planner_mode='validated';
c.enabled_hardware=false; c.max_cycles=25;
c.output_csv=fullfile(agent,'logs',...
    ['integrated_time_llm_csv_' char(datetime('now','Format','yyyyMMdd_HHmmss')) '.csv']);
state=agent_read_state(c);
assert(isfield(state,'limits') && isfield(state,'actuator_positions'),...
    'El simulador no responde en %s',c.endpoint);
letters='ABCDEF'; tokens=cell(1,6);
for k=1:6
    lim=state.limits.(letters(k));
    midpoint=round((double(lim.min)+double(lim.max))/2);
    tokens{k}=sprintf('%s%d',letters(k),midpoint);
end
agent_send_frame(strjoin(tokens,','),c);
pause(2);
session=agent_control_session(c);
cleanup=onCleanup(@() session.finish()); %#ok<NASGU>
done=false;
while ~done
    [~,done]=session.step();
    if ~done, pause(session.poll_period_s); end
end
t=session.finish();
movement=isfinite(t.expected_direction) & t.expected_direction~=0;
report=struct('cycles',height(t),...
    'moves',sum(t.tool=="move_hand" | t.tool=="set_flexion"),...
    'holds',sum(t.tool=="hold_position"),...
    'open_commands',sum(t.applied_direction==-1 & t.tool~="hold_position"),...
    'close_commands',sum(t.applied_direction==1 & t.tool~="hold_position"),...
    'instruction_agreement',sum(t.prediction(movement)==t.expected_direction(movement)),...
    'movement_windows',sum(movement),...
    'median_inference_ms',median(t.inference_ms(2:end)),...
    'median_cycle_ms',median(t.cycle_ms(2:end)),...
    'log_csv',c.output_csv);
fprintf('Time-LLM CSV: %d ciclos, %d aperturas, %d cierres; registro: %s\n',...
    report.cycles,report.open_commands,report.close_commands,report.log_csv);
end
