function fig=start_integrated_gui()
% Interfaz central del agente Time-LLM. La captura tiene programa propio.
base=fileparts(mfilename('fullpath'));
addpath(base,fullfile(base,'acquisition'),fullfile(base,'analysis'));
old=findall(groot,'Type','figure','Name','Agente integrado | Protesis de mano');
for k=1:numel(old), close(old(k)); end
navy=[0 42 92]/255; red=[238 46 36]/255;
bg=[0.95 0.96 0.98];
c0=time_llm_config(); running=false; stopRequested=false; closing=false;
usbBusy=false; myoValidationBusy=false; myoValidationText='';
llmProbeFuture=[]; llmProbeTimer=[]; llmProbeClock=[];
activeSession=[]; controlTimer=[]; activeOutputPath='';
moveCount=0; holdCount=0;
signalBuffer=zeros(0,8); signalMaxSamples=5*c0.fs;
lastSignalDraw=[];
fig=uifigure('Name','Agente integrado | Protesis de mano',...
    'Position',[30 30 1600 1000],'Color',bg,'CloseRequestFcn',@onClose);
fig.WindowState='maximized';
root=uigridlayout(fig,[2 1],'RowHeight',{90,'1x'},...
    'Padding',[0 0 0 0],'RowSpacing',0,'BackgroundColor',bg);
header=uigridlayout(root,[1 3],'ColumnWidth',{400,'1x',200},...
    'Padding',[10 5 10 5],'ColumnSpacing',14,'BackgroundColor',[1 1 1]);
header.Layout.Row=1;
logoPath=fullfile(base,'assets','logo-epn-alan-turing.png');
if isfile(logoPath)
    logo=uiimage(header,'ImageSource',logoPath,'ScaleMethod','fit',...
        'BackgroundColor',[1 1 1],...
        'AltText','Logo EPN y Laboratorio Alan Turing');
    logo.Layout.Column=1;
end
titleBox=uigridlayout(header,[2 1],'RowHeight',{34,24},...
    'Padding',[0 8 0 0],'BackgroundColor',[1 1 1]);
titleBox.Layout.Column=2;
ttl=uilabel(titleBox,'Text','Control mioelectrico de protesis de mano',...
    'FontSize',18,'FontWeight','bold','FontColor',navy); ttl.Layout.Row=1;
sub=uilabel(titleBox,'Text','ATIM-v2  |  MyoMex  |  Planificacion y feedback',...
    'FontSize',11,'FontColor',[0.65 0.31 0.02]); sub.Layout.Row=2;
headBox=uigridlayout(header,[5 1],'RowHeight',{22,13,13,13,13},...
    'Padding',[0 0 0 0],'RowSpacing',0,'BackgroundColor',[1 1 1]);
headBox.Layout.Column=3;
headStatus=uilabel(headBox,'Text','● Listo para configurar',...
    'FontSize',12,'FontWeight','bold','FontColor',navy,...
    'HorizontalAlignment','right');
indicatorLlm=uilabel(headBox,'Text','● LLM: sin comprobar','HorizontalAlignment','right');
indicatorSim=uilabel(headBox,'Text','● Simulador: sin comprobar','HorizontalAlignment','right');
indicatorHardware=uilabel(headBox,'Text','● Prótesis: sin comprobar','HorizontalAlignment','right');
indicatorMyo=uilabel(headBox,'Text','● Myo: desconectado','HorizontalAlignment','right');
indicators=[indicatorLlm indicatorSim indicatorHardware indicatorMyo];
for indicatorIndex=1:4
    indicators(indicatorIndex).Layout.Row=indicatorIndex+1;
    indicators(indicatorIndex).FontSize=10;
    indicators(indicatorIndex).FontColor=[0.45 0.48 0.52];
end

tabs=uitabgroup(root,'SelectionChangedFcn',@onTabChanged); tabs.Layout.Row=2;
controlTab=uitab(tabs,'Title','◉  Control del agente');
serverTab=uitab(tabs,'Title','⌁  Servidor y contexto');
signalTab=uitab(tabs,'Title','∿  Señales sEMG');
historyTab=uitab(tabs,'Title','▤  Historial');
performanceTab=uitab(tabs,'Title','◷  Rendimiento');

% Control del agente
dash=uigridlayout(controlTab,[5 1],...
    'RowHeight',{84,72,100,'1x',44},'Padding',[16 16 16 16],...
    'RowSpacing',12,'BackgroundColor',bg);
inputs=uigridlayout(dash,[2 7],...
    'RowHeight',{23,38},'ColumnWidth',{135,190,145,140,125,140,'1x'},...
    'Padding',[12 6 12 6],'BackgroundColor',[1 1 1]);
inputs.Layout.Row=1;
labels={'Fuente sEMG','Modelo de intencion','Planificador','Destino','Ciclos','Confianza minima','CSV o carpeta de sesion'};
for labelIndex=1:7
    lab=uilabel(inputs,'Text',labels{labelIndex},'FontWeight','bold','FontColor',navy);
    lab.Layout.Row=1; lab.Layout.Column=labelIndex;
end
source=uidropdown(inputs,'Items',{'CSV o sesion grabada','MyoMex en vivo'},...
    'ItemsData',{'csv','myo_mex'},'Value',c0.source,...
    'ValueChangedFcn',@onSourceChanged); place(source,2,1);
modelName=uilabel(inputs,'Text','ATIM-v2 (Time-LLM sEMG)',...
    'FontWeight','bold','FontColor',navy,'Tooltip',...
    'Adaptador temporal de intencion mioelectrica, version 2. Unico modelo activo.');
place(modelName,2,2);
planner=uidropdown(inputs,'Items',{'Validado','LLM remoto'},...
    'ItemsData',{'validated','llm'},'Value',c0.planner_mode,...
    'ValueChangedFcn',@onPlannerChanged); place(planner,2,3);
target=uidropdown(inputs,'Items',{'Simulador','Protesis fisica'},...
    'ItemsData',{'simulator','hardware'},'Value',c0.target); place(target,2,4);
cycles=uieditfield(inputs,'numeric','Value',c0.max_cycles,...
    'Limits',[1 100000],'RoundFractionalValues','on'); place(cycles,2,5);
threshold=uieditfield(inputs,'numeric','Value',c0.min_confidence,...
    'Limits',[0 1]); place(threshold,2,6);
csvPicker=uigridlayout(inputs,[1 3],...
    'ColumnWidth',{'1x',65,80},'Padding',[0 0 0 0],'ColumnSpacing',4);
place(csvPicker,2,7);
csvField=uieditfield(csvPicker,'text','Value',c0.csv_file); place(csvField,1,1);
pickCsv=uibutton(csvPicker,'push','Text','CSV...',...
    'ButtonPushedFcn',@onPickCsv); place(pickCsv,1,2);
pickSession=uibutton(csvPicker,'push','Text','Sesion...',...
    'ButtonPushedFcn',@onPickSession); place(pickSession,1,3);

safety=uigridlayout(dash,[2 4],...
    'RowHeight',{22,34},'ColumnWidth',{170,185,175,'1x'},...
    'Padding',[12 4 12 4],'BackgroundColor',[1 1 1]);
safety.Layout.Row=2;
safetyLabels={'Cierre maximo (%)','Velocidad maxima (%/s)',...
    'Votos consecutivos'};
for safetyIndex=1:3
    lab=uilabel(safety,'Text',safetyLabels{safetyIndex},...
        'FontWeight','bold','FontColor',navy); place(lab,1,safetyIndex);
end
maxClosure=uieditfield(safety,'numeric','Value',c0.max_closure_percent,...
    'Limits',[0 100],'RoundFractionalValues','on',...
    'ValueChangedFcn',@onSafetyChanged); place(maxClosure,2,1);
speedPercent=uieditfield(safety,'numeric',...
    'Value',100*c0.speed_fraction_per_second,'Limits',[1 100]);
place(speedPercent,2,2);
voteCount=uieditfield(safety,'numeric','Value',c0.required_votes,...
    'Limits',[1 10],'RoundFractionalValues','on'); place(voteCount,2,3);
safetyNote=uilabel(safety,...
    'Text','Tope blando por actuador: 0 % abierta → 100 % cerrada',...
    'FontColor',navy); place(safetyNote,2,4);

actions=uigridlayout(dash,[1 6],...
    'ColumnWidth',{180,150,150,170,190,'1x'},...
    'Padding',[12 10 12 10],'BackgroundColor',[1 1 1]);
actions.Layout.Row=3;
startButton=uibutton(actions,'push','Text','▶  Iniciar agente',...
    'BackgroundColor',navy,'FontColor',[1 1 1],...
    'FontWeight','bold','ButtonPushedFcn',@onStart); place(startButton,1,1);
stopButton=uibutton(actions,'push','Text','■  Detener',...
    'BackgroundColor',red,'FontColor',[1 1 1],...
    'Enable','off','ButtonPushedFcn',@onStop); place(stopButton,1,2);
openSimulator=uibutton(actions,'push','Text','Abrir simulador',...
    'ButtonPushedFcn',@onOpenSimulator); place(openSimulator,1,4);
validateMyoButton=uibutton(actions,'push','Text','Validar Myo','Tag','validateMyo',...
    'ButtonPushedFcn',@onValidateMyo); place(validateMyoButton,1,3);
centerSimulator=uibutton(actions,'push','Text','Preparar simulador: 50 %',...
    'ButtonPushedFcn',@onCenterSimulator); place(centerSimulator,1,5);
modeNote=uilabel(actions,'Text','CSV: no requiere Myo Connect. Salida fisica deshabilitada.',...
    'FontColor',[0.35 0.4 0.48],'WordWrap','on'); place(modeNote,1,6);

middle=uigridlayout(dash,[1 2],'ColumnWidth',{'1x','1.3x'},...
    'Padding',[0 0 0 0],'ColumnSpacing',12,'BackgroundColor',bg);
middle.Layout.Row=4;
left=uipanel(middle,'Title','Posicion estimada de los actuadores',...
    'FontWeight','bold','ForegroundColor',navy,'BackgroundColor',[1 1 1]);
left.Layout.Column=1;
leftLayout=uigridlayout(left,[3 1],'RowHeight',{'1x',24,24},...
    'Padding',[12 8 12 8],'RowSpacing',2,'BackgroundColor',[1 1 1]);
ax=uiaxes(leftLayout); ax.Layout.Row=1;
bars=bar(ax,zeros(1,6),'FaceColor',navy);
ax.XTick=1:6; ax.XTickLabel={'A','B','C','D','E','F'};
ax.YLim=[0 100]; ylabel(ax,'Recorrido (%)'); grid(ax,'on');
hold(ax,'on'); limitLine=yline(ax,c0.max_closure_percent,'--',...
    'Tope de cierre','Color',red); hold(ax,'off');
poseLabel=uilabel(leftLayout,'Text','Posicion: sin telemetria',...
    'FontWeight','bold','FontColor',navy); poseLabel.Layout.Row=2;
scaleLabel=uilabel(leftLayout,'Text','0 % = abierta   |   100 % = cerrada',...
    'FontColor',navy); scaleLabel.Layout.Row=3;
right=uipanel(middle,'Title','Decision y llamada de herramienta',...
    'FontWeight','bold','ForegroundColor',navy,'BackgroundColor',[1 1 1]);
right.Layout.Column=2;
rightLayout=uigridlayout(right,[1 1],'Padding',[10 10 10 10],...
    'BackgroundColor',[1 1 1]);
decisionTable=uitable(rightLayout,...
    'ColumnName',{'Ensayo','Ciclo','Intencion','Conf.','Herramienta','Motivo','Trama','Latencia ms'},...
    'ColumnWidth',{135,50,65,55,100,240,210,75},'Data',cell(0,8));
status=uilabel(dash,'Text','Configura el origen y pulsa Iniciar agente.',...
    'FontSize',14,'FontColor',navy); status.Layout.Row=5;

% Servidor remoto y contexto del prompt
remote=uigridlayout(serverTab,[6 3],...
    'RowHeight',{50,70,70,70,290,46},...
    'ColumnWidth',{180,'1x',270},'Padding',[24 18 24 18],...
    'RowSpacing',12,'BackgroundColor',bg,'Scrollable','on');
remoteTitle=uilabel(remote,'Text','Conexiones del agente y contexto de decision',...
    'FontSize',20,'FontWeight','bold','FontColor',navy);
remoteTitle.Layout.Row=1; remoteTitle.Layout.Column=[1 3];
provider=uidropdown(remote,'Items',{'LM Studio','Ollama','API compatible'},...
    'ItemsData',{'lmstudio','ollama','custom'},'Value','lmstudio',...
    'ValueChangedFcn',@onProviderChanged); place(provider,2,1);
llmUrl=uieditfield(remote,'text','Value',c0.llm_url,...
    'ValueChangedFcn',@onLlmUrlChanged); place(llmUrl,2,2);
testLlm=uibutton(remote,'push','Text','Actualizar modelos','ButtonPushedFcn',@onTestLlm);
place(testLlm,2,3);
modelActions=uigridlayout(remote,[2 1],'RowHeight',{22,32},'Padding',[0 0 0 0]);
place(modelActions,3,1);
modelLabel=uilabel(modelActions,'Text','Modelo remoto'); place(modelLabel,1,1);
llmProbeButton=uibutton(modelActions,'Text','Medir / preparar LLM',...
    'Tag','llmProbe','ButtonPushedFcn',@onProbeLlm); place(llmProbeButton,2,1);
modelBox=uigridlayout(remote,[1 2],'ColumnWidth',{230,'1x'},...
    'Padding',[0 0 0 0],'ColumnSpacing',8,'BackgroundColor',bg);
place(modelBox,3,2);
modelList=uidropdown(modelBox,'Items',{'Escribe o actualiza modelos'},...
    'ValueChangedFcn',@onModelSelected); place(modelList,1,1);
llmModel=uieditfield(modelBox,'text','Value',c0.llm_model);
place(llmModel,1,2);
llmTimeoutBox=uigridlayout(remote,[2 2],...
    'RowHeight',{20,32},'ColumnWidth',{'1x','1x'},'Padding',[0 0 0 0],'BackgroundColor',bg);
place(llmTimeoutBox,3,3);
llmTimeoutLabel=uilabel(llmTimeoutBox,'Text','HTTP max. (s)',...
    'FontColor',navy); place(llmTimeoutLabel,1,1);
llmTimeout=uieditfield(llmTimeoutBox,'numeric',...
    'Value',c0.llm_timeout_s,'Limits',[0.5 60]);
place(llmTimeout,2,1);
llmDecisionLabel=uilabel(llmTimeoutBox,'Text','Decision max. (s)','FontColor',navy);
place(llmDecisionLabel,1,2);
llmDecisionTimeout=uieditfield(llmTimeoutBox,'numeric','Value',c0.llm_decision_timeout_s,...
    'Limits',[0.2 10]); place(llmDecisionTimeout,2,2);
simLabel=uilabel(remote,'Text','Simulador'); place(simLabel,4,1);
simUrl=uieditfield(remote,'text','Value',c0.endpoint,...
    'ValueChangedFcn',@onEndpointChanged); place(simUrl,4,2);
testSim=uibutton(remote,'push','Text','Probar conexiones','ButtonPushedFcn',@onTestSim);
place(testSim,4,3);
promptLabel=uilabel(remote,'Text','Contexto del prompt'); place(promptLabel,5,1);
prompt=uitextarea(remote,'Value',cellstr(splitlines(string(c0.context_prompt))));
place(prompt,5,2);
hardwareBox=uigridlayout(remote,[8 1],'RowHeight',{22,30,30,24,54,30,30,30},...
    'Padding',[0 0 0 0],'BackgroundColor',bg); place(hardwareBox,5,3);
hardwareLabel=uilabel(hardwareBox,'Text','Protesis: HTTP / USB',...
    'FontWeight','bold'); hardwareLabel.Layout.Row=1;
hardwareUrl=uieditfield(hardwareBox,'text','Value','',...
    'Placeholder','http://IP-del-ESP32','Tag','hardwareAddress',...
    'ValueChangedFcn',@onEndpointChanged); hardwareUrl.Layout.Row=2;
hardwareEnabled=uicheckbox(hardwareBox,'Text','Habilitar salida fisica',...
    'Value',false); hardwareEnabled.Layout.Row=3;
hardwareMode=uidropdown(hardwareBox,'Items',{'HTTP','USB serial'},...
    'ItemsData',{'http','serial'},'Value',c0.hardware_mode,'Tag','hardwareTransport');
hardwareMode.Layout.Row=3;
hardwareEnabled.Layout.Row=4;
fingerGrid=uigridlayout(hardwareBox,[2 3],'RowHeight',{24,24},...
    'ColumnWidth',{'1x','1x','1x'},'Padding',[0 0 0 0]);
fingerGrid.Layout.Row=5;
fingerChecks=struct();
fingerNames={'A menique','B anular','C medio','D indice','E servo','F pulgar'};
for fingerIndex=1:6
    initialKey=char('A'+fingerIndex-1);
    fingerChecks.(initialKey)=uicheckbox(fingerGrid,'Text',fingerNames{fingerIndex},...
        'Value',false,'Tag',['hardwareFinger' initialKey]);
    if initialKey=='E', fingerChecks.(initialKey).Enable='off'; end
end
usbProbe=uibutton(hardwareBox,'Text','Leer USB / conectar','Tag','usbConnect','ButtonPushedFcn',@onUsbProbe);
usbProbe.Layout.Row=6;
usbZero=uibutton(hardwareBox,'Text','Ver feedback original','Tag','usbRead','ButtonPushedFcn',@onUsbRead);
usbZero.Layout.Row=7;
usbClear=uibutton(hardwareBox,'Text','Cerrar USB','Tag','usbDisconnect','ButtonPushedFcn',@onUsbDisconnect);
usbClear.Layout.Row=8;
hardwareUrl.Placeholder='HTTP: URL | USB: COM13';
serverStatus=uilabel(remote,'Text','Sin pruebas de conexion.','Tag','serverStatus',...
    'FontSize',13,'FontColor',navy); place(serverStatus,6,[1 3]);

% Monitor de las ocho senales y su envolvente RMS de 100 ms.
signalGrid=uigridlayout(signalTab,[5 2],...
    'RowHeight',{'1x','1x','1x','1x',145},...
    'ColumnWidth',{'1x','1x'},'Padding',[16 12 16 12],...
    'RowSpacing',5,'ColumnSpacing',12,'BackgroundColor',bg);
rawLines=gobjects(1,8); envLines=gobjects(1,8);
for plotIndex=1:8
    signalAxes=uiaxes(signalGrid);
    signalAxes.Layout.Row=ceil(plotIndex/2);
    signalAxes.Layout.Column=mod(plotIndex-1,2)+1;
    rawLines(plotIndex)=plot(signalAxes,nan,nan,'Color',navy,'LineWidth',0.7);
    hold(signalAxes,'on');
    envLines(plotIndex)=plot(signalAxes,nan,nan,'Color',[0.85 0.33 0.08],...
        'LineWidth',1.5);
    hold(signalAxes,'off');
    title(signalAxes,sprintf('Canal CH%d',plotIndex-1));
    xlabel(signalAxes,'Tiempo relativo (s)');
    ylabel(signalAxes,'sEMG / RMS');
    xlim(signalAxes,[-5 0]); ylim(signalAxes,[-1 1]); grid(signalAxes,'on');
    if plotIndex==1
        legend(signalAxes,{'sEMG cruda','Envolvente RMS'},...
            'Location','northeast');
    end
end
aggregateAxes=uiaxes(signalGrid);
aggregateAxes.Layout.Row=5; aggregateAxes.Layout.Column=[1 2];
aggregateLine=plot(aggregateAxes,nan,nan,'Color',[0.10 0.48 0.30],...
    'LineWidth',1.6);
title(aggregateAxes,'Envolvente media de los ocho canales');
xlabel(aggregateAxes,'Tiempo relativo (s)');
ylabel(aggregateAxes,'RMS medio');
xlim(aggregateAxes,[-5 0]); ylim(aggregateAxes,[0 1]);
grid(aggregateAxes,'on');

% Historial de la sesion de control
hist=uigridlayout(historyTab,[3 1],'RowHeight',{55,'1x',40},...
    'Padding',[18 18 18 18],'RowSpacing',10,'BackgroundColor',bg);
histTop=uigridlayout(hist,[1 3],'ColumnWidth',{'1x',190,190},...
    'BackgroundColor',bg); histTop.Layout.Row=1;
histTitle=uilabel(histTop,'Text','Registro de decisiones y posiciones',...
    'FontSize',20,'FontWeight','bold','FontColor',navy); place(histTitle,1,1);
loadLog=uibutton(histTop,'push','Text','Cargar ultimo CSV',...
    'ButtonPushedFcn',@onLoadLog); place(loadLog,1,2);
openFolder=uibutton(histTop,'push','Text','Abrir carpeta logs',...
    'ButtonPushedFcn',@onOpenLogs); place(openFolder,1,3);
historyTable=uitable(hist,'ColumnName',{'Ensayo','Ciclo','Intencion','Conf.','Herramienta',...
    'Motivo','Trama','Inferencia ms','Ciclo ms'},...
    'ColumnWidth',{160,60,80,70,140,300,250,110,100},'Data',cell(0,9));
historyTable.Layout.Row=2;
logPath=uilabel(hist,'Text',['Salida: ' c0.output_csv],...
    'FontColor',navy); logPath.Layout.Row=3;
perf=uigridlayout(performanceTab,[3 1],...
    'RowHeight',{44,60,'1x'},'Padding',[18 18 18 18],...
    'RowSpacing',10,'BackgroundColor',bg);
perfTitle=uilabel(perf,'Text','Tiempos de cada etapa del ciclo',...
    'FontSize',20,'FontWeight','bold','FontColor',navy);
perfTitle.Layout.Row=1;
timingSummary=uilabel(perf,'Text','Inicie el agente para medir adquisicion, inferencia, planificacion y envio.',...
    'FontSize',13,'FontColor',navy,'WordWrap','on');
timingSummary.Layout.Row=2;
timingTable=uitable(perf,...
    'ColumnName',{'Ciclo','Adq. ms','Carga ms','Infer. ms','Estado ms','Plan ms',...
    'Valid. ms','Envio ms','Feedback ms','Total ms'},...
    'ColumnWidth',{65,95,95,95,100,95,95,95,100,95},'Data',cell(0,10));
timingTable.Layout.Row=3;
queueModels();
onTestSim([],[]);

    function onStart(~,~)
        if running, return; end
        if ~isempty(llmProbeFuture), status.Text='Espere el resultado de Medir / preparar LLM.'; return; end
        if myoValidationBusy, status.Text='Espere a que termine Validar Myo.'; return; end
        if usbBusy, showUsbStatus('Espere a que termine la operacion USB antes de iniciar el agente.'); return; end
        c=readUiConfig();
        running=true; stopRequested=false;
        activeOutputPath=c.output_csv;
        moveCount=0; holdCount=0;
        signalBuffer=zeros(0,8);
        lastSignalDraw=[];
        for resetIndex=1:8
            rawLines(resetIndex).XData=nan; rawLines(resetIndex).YData=nan;
            envLines(resetIndex).XData=nan; envLines(resetIndex).YData=nan;
        end
        aggregateLine.XData=nan; aggregateLine.YData=nan;
        maxClosure.Editable='off'; speedPercent.Editable='off';
        voteCount.Editable='off';
        hardwareMode.Enable='off'; hardwareUrl.Editable='off'; hardwareEnabled.Enable='off';
        source.Enable='off'; planner.Enable='off'; target.Enable='off';
        usbProbe.Enable='off'; usbZero.Enable='off'; usbClear.Enable='off';
        for fingerKey='ABCDEF', fingerChecks.(fingerKey).Enable='off'; end
        startButton.Enable='off'; stopButton.Enable='on';
        validateMyoButton.Enable='off';
        llmProbeButton.Enable='off';
        headStatus.Text='● Agente en ejecucion';
        status.Text='Iniciando fuente, modelo y telemetria...';
        decisionTable.Data=cell(0,8); historyTable.Data=cell(0,9);
        timingTable.Data=cell(0,10);
        timingSummary.Text='Preparando modelo y telemetria...';
        try
            activeSession=agent_control_session(c);
            updateMyoIndicator();
            if strcmp(c.target,'simulator')
                paintIndicator(indicatorSim,'Simulador','OK',true);
            else
                paintIndicator(indicatorHardware,'Prótesis','OK',true);
            end
            if stopRequested
                finishRun(true,[]);
                return
            end
            controlTimer=timer('ExecutionMode','fixedSpacing',...
                'BusyMode','drop','Period',activeSession.poll_period_s,...
                'TimerFcn',@onControlTick);
            start(controlTimer);
            status.Text='Agente activo. Pulsa Detener para finalizar y guardar.';
        catch err
            finishRun(true,err);
        end
    end

    function onControlTick(~,~)
        if ~running || stopRequested || isempty(activeSession), return; end
        try
            [snapshot,done]=activeSession.step();
            if ~isempty(snapshot), onCycle(snapshot); end
            if done, finishRun(false,[]); end
        catch err
            finishRun(true,err);
        end
    end

    function finishRun(wasStopped,runError)
        if ~isempty(controlTimer) && isvalid(controlTimer)
            stop(controlTimer); delete(controlTimer);
        end
        controlTimer=[];
        r=[];
        if ~isempty(activeSession)
            try
                r=activeSession.finish();
            catch err
                runError=err;
            end
        end
        activeSession=[]; running=false;
        updateMyoIndicator();
        if ~isvalid(fig), return; end
        startButton.Enable='on'; stopButton.Enable='off';
        validateMyoButton.Enable='on';
        llmProbeButton.Enable='on';
        maxClosure.Editable='on'; speedPercent.Editable='on';
        voteCount.Editable='on';
        hardwareMode.Enable='on'; hardwareUrl.Editable='on'; hardwareEnabled.Enable='on';
        source.Enable='on'; planner.Enable='on'; target.Enable='on';
        usbProbe.Enable='on'; usbZero.Enable='on'; usbClear.Enable='on';
        for fingerKey='ABCDF', fingerChecks.(fingerKey).Enable='on'; end
        headStatus.Text='● Agente detenido';
        if ~isempty(runError)
            status.Text=['Error: ' runError.message];
            serverStatus.Text=status.Text;
            status.Tooltip=getReport(runError,'extended','hyperlinks','off');
            if strcmp(target.Value,'hardware')
                paintIndicator(indicatorHardware,'Protesis','Sesion interrumpida; reconectar',false);
            end
            warning('Agente:RunFailed','%s',runError.message);
        elseif ~isempty(r)
            if wasStopped
                status.Text=sprintf('Detenido: %d ciclos, %d movimientos, %d retenciones. CSV: %s',...
                    height(r),moveCount,holdCount,activeOutputPath);
            else
                status.Text=sprintf('Sesion terminada: %d ciclos, %d movimientos, %d retenciones. CSV: %s',...
                    height(r),moveCount,holdCount,activeOutputPath);
            end
            if ~wasStopped && strcmp(source.Value,'csv') && ...
                    ismember('expected_direction',r.Properties.VariableNames)
                valid=isfinite(r.expected_direction) & r.expected_direction~=0;
                if any(valid)
                    correct=sum(r.prediction(valid)==r.expected_direction(valid));
                    status.Text=sprintf('Sesion: %d ciclos | movimientos acertados: %d/%d | Registro: %s',...
                        height(r),correct,sum(valid),activeOutputPath);
                end
            end
            logPath.Text=['Salida: ' activeOutputPath];
        end
        if closing, delete(fig); end
    end

    function onCycle(s)
        if ~isvalid(fig), return; end
        updateMyoIndicator();
        if isfield(s,'raw') && ~isempty(s.raw)
            signalBuffer=[signalBuffer;double(s.raw)];
            if size(signalBuffer,1)>signalMaxSamples
                signalBuffer=signalBuffer(end-signalMaxSamples+1:end,:);
            end
            if tabs.SelectedTab==signalTab && ...
                    (isempty(lastSignalDraw) || toc(lastSignalDraw)>=0.4)
                renderSignals();
            end
        end
        if strcmp(s.tool,'move_hand')
            moveCount=moveCount+1;
        else
            holdCount=holdCount+1;
        end
        signs={'Abrir','Reposo','Cerrar'};
        intent=signs{s.prediction+2};
        row={s.trial_id,s.cycle,intent,round(s.confidence,2),...
            s.tool,s.reason,s.frame,...
            round(s.cycle_ms)};
        current=decisionTable.Data; current(end+1,:)=row;
        if size(current,1)>30, current=current(end-29:end,:); end
        decisionTable.Data=current;
        history=historyTable.Data;
        history(end+1,:)={s.trial_id,s.cycle,intent,round(s.confidence,2),...
            s.tool,s.reason,s.frame,round(s.inference_ms),round(s.cycle_ms)};
        if size(history,1)>200, history=history(end-199:end,:); end
        historyTable.Data=history;
        if isfield(s,'acquisition_ms')
            timing={s.cycle,round(s.acquisition_ms,1),round(s.model_load_ms,1),...
                round(s.inference_ms,1),...
                round(s.state_ms,1),round(s.planner_ms,1),...
                round(s.validation_ms,1),round(s.send_ms,1),...
                round(s.feedback_ms,1),round(s.cycle_ms,1)};
            recent=timingTable.Data; recent(end+1,:)=timing;
            if size(recent,1)>100, recent=recent(end-99:end,:); end
            timingTable.Data=recent;
            timingSummary.Text=sprintf(['Ultimo ciclo %d: adquisicion %.0f ms, inferencia %.0f ms, ' ...
                'estado %.0f ms, planificacion %.0f ms, envio %.0f ms; total %.0f ms.'],...
                s.cycle,s.acquisition_ms,s.inference_ms,s.state_ms,...
                s.planner_ms,s.send_ms,s.cycle_ms);
        end
        letters='ABCDEF'; values=zeros(1,6);
        for axisIndex=1:6
            key=letters(axisIndex); lim=s.limits.(key);
            values(axisIndex)=100*(s.positions.(key)-lim.min)/(lim.max-lim.min);
        end
        bars.YData=max(0,min(100,values));
        poseLabel.Text=sprintf('Posicion media: %.0f %% cerrada',mean(values));
        if strcmp(s.frame,'S')
            status.Text=sprintf('Ciclo %d | %s | %s',s.cycle,intent,s.reason);
        else
            status.Text=sprintf('Ciclo %d | %s | movimiento enviado | %.0f ms',...
                s.cycle,intent,s.cycle_ms);
        end
        if isfield(s,'expected_direction') && isfinite(s.expected_direction)
            expected=signs{s.expected_direction+2};
            status.Text=sprintf('%s | CSV esperado: %s',status.Text,expected);
        end
        status.Text=sprintf('%s | Ensayo: %s (%d)',...
            status.Text,s.trial_id,s.trial_cycle);
        if strcmp(source.Value,'myo_mex')
            status.Text=sprintf('%s | sEMG MAV: %.4f',status.Text,s.emg_mav);
            modeNote.Text=sprintf('Myo activo | movimientos: %d | retenciones: %d | MAV: %.4f',...
                moveCount,holdCount,s.emg_mav);
        end
    end

    function onTabChanged(~,~)
        updateMyoIndicator();
        if tabs.SelectedTab==signalTab && ~isempty(signalBuffer)
            renderSignals();
        end
    end

    function renderSignals()
        if isempty(signalBuffer), return; end
        envelope=sqrt(movmean(signalBuffer.^2,round(0.1*c0.fs),1));
        displayIndex=1:4:size(signalBuffer,1);
        if displayIndex(end)~=size(signalBuffer,1)
            displayIndex=[displayIndex,size(signalBuffer,1)];
        end
        timeAxis=(displayIndex(:)-size(signalBuffer,1))/c0.fs;
        for traceIndex=1:8
            rawLines(traceIndex).XData=timeAxis;
            rawLines(traceIndex).YData=signalBuffer(displayIndex,traceIndex);
            envLines(traceIndex).XData=timeAxis;
            envLines(traceIndex).YData=envelope(displayIndex,traceIndex);
        end
        aggregateLine.XData=timeAxis;
        aggregateLine.YData=mean(envelope(displayIndex,:),2);
        lastSignalDraw=tic;
    end

    function c=readUiConfig()
        c=time_llm_config();
        c.source=source.Value; c.model_mode='time_llm';
        c.planner_mode=planner.Value; c.target=target.Value;
        c.max_cycles=cycles.Value; c.min_confidence=threshold.Value;
        c.max_closure_percent=maxClosure.Value;
        c.speed_fraction_per_second=speedPercent.Value/100;
        c.required_votes=voteCount.Value;
        c.csv_file=csvField.Value; c.endpoint=simUrl.Value;
        c.llm_url=llmUrl.Value; c.llm_model=llmModel.Value;
        c.llm_provider=provider.Value;
        c.llm_timeout_s=llmTimeout.Value;
        c.llm_decision_timeout_s=llmDecisionTimeout.Value;
        c.context_prompt=strjoin(prompt.Value,newline);
        c.hardware_url=hardwareUrl.Value;
        c.enabled_hardware=hardwareEnabled.Value;
        c.hardware_mode=hardwareMode.Value;
        % Inyeccion de puerto simulado para pruebas de callbacks sin hardware.
        if isappdata(fig,'UsbSerialFactory')
            c.usb_serial_factory=getappdata(fig,'UsbSerialFactory');
        end
        if strcmp(c.hardware_mode,'serial'), c.serial_port=strtrim(hardwareUrl.Value); end
        for fingerKey='ABCDEF'
            c.enabled_actuators.(fingerKey)=fingerChecks.(fingerKey).Value;
        end
        c.output_csv=fullfile(base,'logs',...
            ['integrated_' char(datetime('now','Format','yyyyMMdd_HHmmss')) '.csv']);
    end

    function onUsbProbe(~,~)
        if running, showUsbStatus('Detenga el agente antes de conectar USB.'); return; end
        if ~beginUsbAction(), return; end
        try
            c=readUiConfig(); assert(strcmp(c.hardware_mode,'serial'),'Seleccione USB serial.');
            assert(~isempty(c.serial_port),'Escriba el puerto USB, por ejemplo COM13.');
            showUsbStatus(['Preparando lectura USB en ' c.serial_port '...']);
            drawnow;
            if isappdata(fig,'UsbConfirmConnection')
                confirm=getappdata(fig,'UsbConfirmConnection'); answer=confirm();
            else
                answer=uiconfirm(fig,...
                    'Abrir USB puede reiniciar ESP32. Confirme protesis en banco y potencia de actuadores aislada.',...
                    'Conexion USB','Options',{'Conectar','Cancelar'},'DefaultOption',2,'CancelOption',2);
            end
            if ~strcmp(answer,'Conectar')
                showUsbStatus('Conexion USB cancelada.'); endUsbAction(); return
            end
            showUsbStatus(['Conectando a ' c.serial_port ': esperando dos lineas de encoders (hasta 4 s)...']);
            drawnow;
            r=agent_usb_transport('connect',[],c);
            p=r.positions;
            showUsbStatus(sprintf('USB conectado (%s): A=%d B=%d C=%d D=%d F=%d | E objetivo=%d | solo lectura',...
                c.serial_port,p.A,p.B,p.C,p.D,p.F,p.E));
            paintIndicator(indicatorHardware,'Protesis','USB recibido',true);
        catch err
            endUsbAction(); showUsbError(err); return
        end
        endUsbAction();
    end

    function onUsbRead(~,~)
        if running, showUsbStatus('El agente ya esta leyendo el feedback durante la ejecucion.'); return; end
        if ~beginUsbAction(), return; end
        try
            c=readUiConfig(); assert(strcmp(c.hardware_mode,'serial'),'Seleccione USB serial.');
            showUsbStatus('Actualizando feedback USB...'); drawnow;
            r=agent_usb_transport('state',[],c); p=r.positions;
            showUsbStatus(sprintf('Feedback USB: A=%d B=%d C=%d D=%d F=%d E objetivo=%d | edad %.2f s',...
                p.A,p.B,p.C,p.D,p.F,p.E,r.feedback_age_s));
        catch err
            endUsbAction(); showUsbError(err); return
        end
        endUsbAction();
    end

    function onUsbDisconnect(~,~)
        if running, showUsbStatus('Use Detener agente antes de cerrar USB.'); return; end
        if ~beginUsbAction(), return; end
        try
            c=readUiConfig(); assert(strcmp(c.hardware_mode,'serial'),'Seleccione USB serial.');
            agent_usb_transport('close',[],c);
            showUsbStatus('USB cerrado. El cierre no confirma corte de potencia ni parada fisica.');
            paintIndicator(indicatorHardware,'Protesis','USB cerrado',false);
        catch err
            endUsbAction(); showUsbError(err); return
        end
        endUsbAction();
    end

    function showUsbStatus(message)
        if ~isvalid(fig), return; end
        status.Text=message;
        serverStatus.Text=message;
        serverStatus.Tooltip=message;
    end

    function onProbeLlm(~,~)
        if running||~isempty(llmProbeFuture), return; end
        try
            c=readUiConfig();
            serverStatus.Text=['Preparando trabajador y midiendo tool calling de ' c.llm_model ' (sin motores)...'];
            llmProbeButton.Enable='off'; startButton.Enable='off'; drawnow;
            if ~isvalid(fig), return; end
            llmProbeClock=tic;
            llmProbeFuture=parfeval(backgroundPool,@agent_llm_probe,1,c);
            llmProbeTimer=timer('ExecutionMode','fixedSpacing','BusyMode','drop',...
                'Period',0.1,'TimerFcn',@pollLlmProbe);
            start(llmProbeTimer);
        catch err
            finishLlmProbe(['No se pudo medir LLM: ' err.message]);
        end
    end

    function pollLlmProbe(~,~)
        if isempty(llmProbeFuture), return; end
        if strcmp(llmProbeFuture.State,'finished')
            try
                report=fetchOutputs(llmProbeFuture); metrics=report.metrics;
                if report.ok
                    text=sprintf('LLM %s: %.0f ms HTTP | %.0f ms total | %.0f tokens entrada / %.0f salida | %d bytes.',...
                        report.model,metrics.http_ms,metrics.total_ms,metrics.prompt_tokens,...
                        metrics.completion_tokens,metrics.payload_bytes);
                    text=[text sprintf(' Primera: %.0f ms; preparacion: %d consultas.',...
                        report.first_ms,numel(report.samples))];
                    if metrics.total_ms>1000*llmDecisionTimeout.Value
                        text=[text ' Supera el plazo de decision; no es apto con este ajuste.'];
                    end
                else
                    text=['Prueba LLM sin herramienta valida: ' report.reason];
                end
                finishLlmProbe(text);
            catch err
                finishLlmProbe(['Error al medir LLM: ' err.message]);
            end
        elseif toc(llmProbeClock)>20
            cancel(llmProbeFuture);
            finishLlmProbe('Prueba LLM cancelada tras 20 s. Verifique que el modelo este cargado en el servidor.');
        end
    end

    function finishLlmProbe(message)
        if ~isempty(llmProbeTimer)&&isvalid(llmProbeTimer)
            stop(llmProbeTimer); delete(llmProbeTimer);
        end
        llmProbeTimer=[]; llmProbeFuture=[];
        if isvalid(fig)
            serverStatus.Text=message; serverStatus.Tooltip=message; status.Text=message;
            llmProbeButton.Enable='on'; startButton.Enable='on';
        end
    end

    function showUsbError(err)
        if ~isvalid(fig), return; end
        showUsbStatus(['Error USB: ' err.message]);
        paintIndicator(indicatorHardware,'Protesis','Error USB',false);
        uialert(fig,err.message,'Error de conexion USB');
    end

    function available=beginUsbAction()
        available=~usbBusy;
        if ~available, showUsbStatus('Operacion USB en curso; espere el resultado.'); return; end
        usbBusy=true;
        usbProbe.Enable='off'; usbZero.Enable='off'; usbClear.Enable='off';
    end

    function endUsbAction()
        usbBusy=false;
        if isvalid(fig)&&~running
            usbProbe.Enable='on'; usbZero.Enable='on'; usbClear.Enable='on';
        end
    end

    function onStop(~,~)
        if ~running || stopRequested, return; end
        stopRequested=true;
        status.Text='Deteniendo y guardando registro...';
        finishRun(true,[]);
    end

    function onSourceChanged(~,~)
        if strcmp(source.Value,'myo_mex')
            modeNote.Text='MyoMex en vivo: abre Myo Connect y conecta el brazalete.';
            cycles.Value=100000; % se controla con Detener
        else
            modeNote.Text='CSV: no requiere Myo Connect. Salida fisica deshabilitada.';
            try
                trials=load_replay_trials(csvField.Value,c0.window_samples);
                cycles.Value=sum([trials.windows]);
            catch
                cycles.Value=c0.max_cycles;
            end
        end
        onPlannerChanged([],[]);
    end

    function onPlannerChanged(~,~)
        if strcmp(planner.Value,'llm')
            modeNote.Text='LLM remoto: la orden se confirma con sEMG reciente antes de mover.';
        elseif strcmp(source.Value,'myo_mex')
            modeNote.Text='MyoMex en vivo: abre Myo Connect y conecta el brazalete.';
        else
            modeNote.Text='CSV: no requiere Myo Connect. Salida fisica deshabilitada.';
        end
    end

    function onSafetyChanged(~,~)
        limitLine.Value=maxClosure.Value;
        centerSimulator.Text=sprintf('Preparar simulador: %.0f %%',...
            min(50,maxClosure.Value));
        safetyNote.Text=sprintf('Cierre permitido: 0-%.0f %% del recorrido de cada actuador',...
            maxClosure.Value);
    end

    function onTestLlm(~,~)
        queueModels();
    end

    function onProviderChanged(~,~)
        if strcmp(provider.Value,'ollama')
            llmUrl.Value='http://127.0.0.1:11434/v1/chat/completions';
        elseif strcmp(provider.Value,'lmstudio')
            llmUrl.Value='http://127.0.0.1:1234/v1/chat/completions';
        end
        onLlmUrlChanged([],[]);
    end

    function onLlmUrlChanged(~,~)
        queueModels();
    end

    function onModelSelected(~,~)
        if ~strcmp(modelList.Value,'Escribe o actualiza modelos')
            llmModel.Value=modelList.Value;
        end
    end

    function onEndpointChanged(~,~)
        paintIndicator(indicatorSim,'Simulador','Sin comprobar',false);
        paintIndicator(indicatorHardware,'Prótesis','Sin comprobar',false);
    end

    function queueModels()
        paintIndicator(indicatorLlm,'LLM','Comprobando',false);
        serverStatus.Text='Consultando modelos disponibles...';
        drawnow limitrate nocallbacks;
        try
            ids=agent_list_llm_models(llmUrl.Value);
            if isempty(ids)
                modelList.Items={'Sin modelos disponibles'};
                paintIndicator(indicatorLlm,'LLM','Sin modelos',false);
                serverStatus.Text='Servidor accesible, sin modelos cargados.';
            else
                modelList.Items=cellstr(ids);
                chosen=char(ids(1));
                if any(ids==string(llmModel.Value))
                    chosen=char(llmModel.Value);
                end
                modelList.Value=chosen;
                llmModel.Value=chosen;
                paintIndicator(indicatorLlm,'LLM','Conectado',true);
                serverStatus.Text=sprintf('%d modelo(s) disponibles en %s.',...
                    numel(ids),provider.Value);
            end
        catch err
            modelList.Items={'Sin conexión'};
            paintIndicator(indicatorLlm,'LLM','Sin conexión',false);
            serverStatus.Text=['No se pudieron cargar modelos: ' err.message];
        end
    end

    function updateMyoIndicator()
        myoActive=false;
        if running && ~isempty(activeSession)
            myoActive=myoActive || activeSession.myo_status();
        end
        if myoActive, paintIndicator(indicatorMyo,'Myo','Conectado',true);
        elseif ~isempty(myoValidationText)
            paintIndicator(indicatorMyo,'Myo',myoValidationText,false);
        else, paintIndicator(indicatorMyo,'Myo','Desconectado',false); end
    end

    function onValidateMyo(~,~)
        if running||myoValidationBusy, return; end
        myoValidationBusy=true; validateMyoButton.Enable='off'; startButton.Enable='off';
        myoValidationText='Validando'; updateMyoIndicator();
        status.Text='Validando Myo: comprobando llegada de muestras sEMG. No se enviaran ordenes a la protesis.';
        drawnow;
        try
            result=validate_myo_connection();
            if ~isvalid(fig), myoValidationBusy=false; return; end
            stamp=datetime('now','TimeZone','America/Guayaquil','Format','HH:mm:ss');
            myoValidationText=['Validado ' char(stamp) ' (sesion cerrada)'];
            status.Text=sprintf('Myo validado: %d canales y %d muestras nuevas. Prueba finalizada; Iniciar abrira su propia sesion.',...
                result.channels,result.new_samples);
        catch err
            myoValidationText='Validacion fallida';
            if isvalid(fig)
                status.Text=['Error al validar Myo: ' err.message];
                uialert(fig,err.message,'Validar Myo');
            end
        end
        myoValidationBusy=false;
        if isvalid(fig)
            validateMyoButton.Enable='on'; startButton.Enable='on'; updateMyoIndicator();
        end
    end

    function paintIndicator(label,name,detail,connected)
        label.Text=sprintf('● %s: %s',name,detail);
        if connected, label.FontColor=[0.10 0.55 0.25];
        else, label.FontColor=[0.65 0.35 0.15]; end
    end

    function onTestSim(~,~)
        try
            s=webread([simUrl.Value '/api/state'],weboptions('Timeout',3));
            serverStatus.Text=['Simulador conectado. Perfil: ' char(s.profile)];
            paintIndicator(indicatorSim,'Simulador','OK',true);
        catch err
            serverStatus.Text=['Simulador no responde: ' err.message];
            paintIndicator(indicatorSim,'Simulador','Sin conexión',false);
        end
        if strcmp(hardwareMode.Value,'serial')
            paintIndicator(indicatorHardware,'Protesis','USB: usar Leer USB',false);
        elseif isempty(strtrim(hardwareUrl.Value))
            paintIndicator(indicatorHardware,'Prótesis','Sin configurar',false);
        else
            ok=agent_probe_endpoint(hardwareUrl.Value,'hardware');
            if ok, paintIndicator(indicatorHardware,'Prótesis','OK',true);
            else, paintIndicator(indicatorHardware,'Prótesis','Sin conexión',false); end
        end
    end

    function onPickCsv(~,~)
        [name,folder]=uigetfile('*.csv','Elegir ensayo CSV',fileparts(csvField.Value));
        if isequal(name,0), return; end
        csvField.Value=fullfile(folder,name);
        source.Value='csv';
        trials=load_replay_trials(csvField.Value,c0.window_samples);
        cycles.Value=sum([trials.windows]);
        status.Text=sprintf('Ensayo seleccionado: %s | %d ventanas',...
            trials(1).id,cycles.Value);
    end

    function onPickSession(~,~)
        startFolder=fileparts(csvField.Value);
        if isfolder(csvField.Value), startFolder=csvField.Value; end
        folder=uigetdir(startFolder,'Elegir carpeta de sesion sEMG');
        if isequal(folder,0), return; end
        try
            trials=load_replay_trials(folder,c0.window_samples);
            csvField.Value=folder; source.Value='csv';
            cycles.Value=sum([trials.windows]);
            status.Text=sprintf('Sesion seleccionada: %d ensayos, %d ventanas',...
                numel(trials),cycles.Value);
        catch err
            uialert(fig,err.message,'Sesion no valida');
        end
    end

    function onLoadLog(~,~)
        files=dir(fullfile(base,'logs','integrated_*.csv'));
        if isempty(files), status.Text='Aun no hay registros integrados.'; return; end
        [~,idx]=max([files.datenum]);
        p=fullfile(files(idx).folder,files(idx).name);
        t=readtable(p,'TextType','string');
        labels={'Abrir','Reposo','Cerrar'};
        names=arrayfun(@(v) labels{v+2},t.prediction,'UniformOutput',false);
        trialNames=repmat({''},height(t),1);
        if ismember('trial_id',t.Properties.VariableNames)
            trialNames=cellstr(t.trial_id);
        end
        recentRows=max(1,height(t)-199):height(t);
        historyTable.Data=[trialNames(recentRows),num2cell(t.cycle(recentRows)),...
            names(recentRows),num2cell(t.confidence(recentRows)),...
            cellstr(t.tool(recentRows)),cellstr(t.reason(recentRows)),...
            cellstr(t.frame(recentRows)),num2cell(t.inference_ms(recentRows)),...
            num2cell(t.cycle_ms(recentRows))];
        timingColumns={'acquisition_ms','model_load_ms','inference_ms',...
            'state_ms','planner_ms','validation_ms','send_ms','feedback_ms','cycle_ms'};
        if all(ismember(timingColumns,t.Properties.VariableNames))
            startRow=max(1,height(t)-99);
            timingTable.Data=[num2cell(t.cycle(startRow:end)),...
                num2cell(t{startRow:end,timingColumns})];
            timingSummary.Text=sprintf('Registro cargado: %d ciclos con tiempos por etapa.',height(t));
        else
            timingTable.Data=cell(0,10);
            timingSummary.Text='El registro anterior no contiene tiempos por etapa.';
        end
        logPath.Text=['Salida: ' p];
    end

    function onOpenSimulator(~,~)
        web([simUrl.Value '/'],'-browser');
    end

    function onCenterSimulator(~,~)
        if running
            status.Text='Deten el agente antes de preparar el simulador.';
            return
        end
        try
            c=readUiConfig(); c.target='simulator';
            s=agent_read_state(c);
            letters='ABCDEF'; tokens=cell(1,6);
            for actuatorIndex=1:6
                key=letters(actuatorIndex); lim=s.limits.(key);
                initialFraction=min(0.5,maxClosure.Value/100);
                midpoint=floor(double(lim.min)+initialFraction*...
                    double(lim.max-lim.min));
                tokens{actuatorIndex}=sprintf('%c%d',key,midpoint);
            end
            agent_send_frame(strjoin(tokens,','),c);
            status.Text=sprintf('Simulador preparado al %.0f %%. Ya puedes iniciar.',...
                min(50,maxClosure.Value));
            poseLabel.Text=sprintf('Objetivo inicial: %.0f %% cerrada',...
                min(50,maxClosure.Value));
        catch err
            status.Text=['No se pudo preparar el simulador: ' err.message];
        end
    end

    function onOpenLogs(~,~)
        winopen(fullfile(base,'logs'));
    end

    function onClose(~,~)
        if ~isempty(llmProbeFuture), try, cancel(llmProbeFuture); catch, end; end
        if ~isempty(llmProbeTimer)&&isvalid(llmProbeTimer)
            stop(llmProbeTimer); delete(llmProbeTimer);
        end
        try, agent_usb_transport('close',[],c0); catch, end
        if running
            closing=true; onStop([],[]);
            return
        end
        delete(fig);
    end
end

function place(component,row,column)
component.Layout.Row=row; component.Layout.Column=column;
end
