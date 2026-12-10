function verificar_control_usb()
% Firmware original simulado: sin hardware, sin ACK inventado ni nuevos comandos.
root=fileparts(fileparts(mfilename('fullpath'))); addpath(fullfile(root,'agent-matlab'));
support=fullfile(root,'scripts','testsupport'); addpath(support);
pathCleanup=onCleanup(@() rmpath(support)); %#ok<NASGU>
c=time_llm_config(); c.target='hardware'; c.hardware_mode='serial';
c.hardware_lookahead_s=c.period_s; % pruebas de paso con el horizonte de un periodo
c.enabled_actuators.A=true; c.enabled_hardware=true; c.serial_port='FAKE';
c.source='myo_mex';
first='Posicion Actual del Motor 1: 10  Motor 2: -18  Motor 3: 9';
second='Posicion Actual del Motor 4: 11  Motor 5: 17  Servomotor: 121';
[~,pending]=agent_usb_parse_line(first,[],1);
[sample,pending]=agent_usb_parse_line(second,pending,1.1);
assert(sample.B==-18&&sample.E==121&&isempty(pending));
[sample,~]=agent_usb_parse_line(second,[],1.2); assert(isempty(sample));
[~,pending]=agent_usb_parse_line(first,[],1);
[sample,~]=agent_usb_parse_line(second,pending,3); assert(isempty(sample));
[~,pending]=agent_usb_parse_line(first,[],1);
[~,pending]=agent_usb_parse_line('rst:0x1 boot:0x13',pending,1.1);
[sample,~]=agent_usb_parse_line(second,pending,1.2); assert(isempty(sample));
[sample,~]=agent_usb_parse_line('130J104J110J88J121J26J0',[],1); assert(isempty(sample));
state=struct();
for key='ABCDEF'
    bound=c.hardware_limits.(key);
    state.limits.(key)=struct('min',bound(1),'max',bound(2));
    state.actuator_positions.(key)=100;
end
state.actuator_positions.B=-18; state.actuator_positions.E=121; before=state;
call=struct('name','move_hand','arguments',struct('direction',1,...
    'speed_fraction_per_second',c.speed_fraction_per_second));
frame=agent_validate_tool(call,state,c);
assert(strcmp(frame,'A142,B0,C100,D100,E121,F100')&&isequal(state,before));
assert(strcmp(agent_usb_filter_frame(frame,c),'A142'));
c.enabled_actuators.C=true;
assert(strcmp(agent_usb_filter_frame(frame,c),'A142,C100'));
assert(strcmp(agent_usb_filter_frame('A142,C100',c),'A142,C100'));
for bad={'ARM','C','X','A601','A1,A2','A10,S','E999','A-1','A1 B2'}
    rejects(@() agent_usb_filter_frame(bad{1},c));
end
c.enabled_actuators.C=false;
c.target='simulator'; state.actuator_positions.B=100; state.actuator_positions.E=0;
assert(strcmp(agent_validate_tool(call,state,c),'A142,B138,C142,D138,E9,F128'));
c.target='hardware'; agent_hardware_preflight(c);
slow=c; slow.enabled_actuators.A=false; slow.enabled_actuators.C=true;
slow.speed_fraction_per_second=0.1;
rejects(@() agent_hardware_preflight(slow));
slow.speed_fraction_per_second=0.175; agent_hardware_preflight(slow);
slow.speed_fraction_per_second=0.2;
assert(floor(slow.speed_fraction_per_second*slow.period_s*600)==24);
agent_hardware_preflight(slow);
withLlm=c; withLlm.planner_mode='llm'; agent_hardware_preflight(withLlm);
bad=c; bad.source='csv'; rejects(@() agent_hardware_preflight(bad));
bad=c; bad.enabled_hardware=false; rejects(@() agent_hardware_preflight(bad));
writes={}; created=[]; factoryCalls=0; jsonOnly=true;
c.usb_serial_factory=@factory;
c.output_csv=fullfile(root,'resultados','validacion','usb_diagnostic_test','test.csv');
agent_usb_transport('close',[],c);
rejects(@() agent_usb_transport('connect',[],c));
assert(isempty(writes),'La conexion pasiva transmitio comandos.');
jsonOnly=false;
reply=agent_usb_transport('connect',[],c);
assert(reply.positions.B==-18&&reply.positions.E==121&&isempty(writes));
feedback=agent_read_state(c);
assert(feedback.actuator_positions.F==17 && ~feedback.command_acknowledged);
agent_usb_transport('arm',[],c);
assert(isequal(writes,{'S'}),'Inicio debe intentar unicamente S original.');
reply=agent_usb_transport('send',frame,c);
assert(strcmp(reply.transmitted_frame,'A142')&&~reply.acknowledged);
assert(created.Positions.B==-18&&created.Positions.E==121);
created.Streaming=false; created.Bytes=uint8(sprintf('rst:0x1 boot:0x13\r\n'));
try
    agent_usb_transport('state',[],c); error('test:ExpectedError','No se detecto reinicio.');
catch err
    assert(strcmp(err.identifier,'HandiUSB:Restart')&&contains(err.message,'Diagnostico USB:'));
    diagnosticPath=regexp(err.message,'Diagnostico USB: ([^\r\n]+)','tokens','once');
end
diagnostic=jsondecode(fileread(diagnosticPath{1}));
assert(strcmp(diagnostic.identifier,'HandiUSB:Restart')&&diagnostic.complete_samples>0);
assert(diagnostic.simulated_transport&&~isempty(diagnostic.recent_lines));
assert(strcmp(writes{end},'S'),'No se intento S al fallar la comunicacion.');
calls=factoryCalls; rejects(@() agent_usb_transport('state',[],c));
assert(factoryCalls==calls,'Hubo reconexion automatica.');
agent_usb_transport('connect',[],c); agent_usb_transport('arm',[],c);
created.Streaming=false; created.Bytes=uint8([]);
short=c; short.serial_max_feedback_age_s=0.02; short.serial_feedback_wait_s=0.02;
pause(0.03); rejects(@() agent_usb_transport('state',[],short));
assert(strcmp(writes{end},'S'),'No se intento S con feedback caducado.');
agent_usb_transport('close',[],c);
for text=writes
    assert(strcmp(text{1},'S')||~isempty(regexp(text{1},'^A\d+$','once')),...
        'Se envio un comando ajeno al firmware o un eje no seleccionado.');
end
files={'agent_usb_transport.m','agent_usb_parse_line.m','agent_usb_filter_frame.m',...
    'agent_read_state.m','agent_validate_tool.m','agent_control_session.m','start_integrated_gui.m'};
for i=1:numel(files)
    issues=checkcode(fullfile(root,'agent-matlab',files{i}),'-id');
    assert(~any(strcmp({issues.id},'SYNER')),'Error de sintaxis en %s.',files{i});
end
fprintf('USB_ORIGINAL_AGENT_OK: feedback, filtro, comandos originales y simulador.\n');
    function device=factory(varargin) %#ok<INUSD>
        device=UsbOriginalFake(@capture,jsonOnly); created=device; factoryCalls=factoryCalls+1;
    end
    function capture(text)
        writes{end+1}=text;
    end
end
function rejects(action)
rejected=false; try, action(); catch, rejected=true; end
assert(rejected,'Se acepto una operacion invalida.');
end
