function fig=start_integrated_gui()
% Interfaz central del agente Time-LLM. La captura tiene programa propio.
% Pestanas: Control en vivo, Servidor/niveles/protesis, Senales sEMG,
% Historial de la sesion y Rendimiento por etapa.
base=fileparts(mfilename('fullpath'));
addpath(base,fullfile(base,'acquisition'),fullfile(base,'analysis'));
old=findall(groot,'Type','figure','Name','Agente integrado | Protesis de mano');
for oldIndex=1:numel(old), close(old(oldIndex)); end

% ------------------------------------------------------------------ Tema
navy=[0 42 92]/255; red=[238 46 36]/255; orange=[0.85 0.42 0.10];
bg=[0.94 0.95 0.97]; card=[1 1 1]; muted=[0.42 0.46 0.52]; ink=[0.13 0.16 0.22];
green=[0.10 0.55 0.25];
intentColors=[0.00 0.53 0.56; 0.55 0.58 0.62; 0.85 0.42 0.10]; % abrir, reposo, cerrar
intentNames={'ABRIR','REPOSO','CERRAR'};
intentShort={'Abrir','Reposo','Cerrar'};
stageNames={'Adquisicion','Inferencia','Estado','Planificacion','Validacion','Envio','Feedback'};
stageFields={'acquisition_ms','inference_ms','state_ms','planner_ms','validation_ms','send_ms','feedback_ms'};
stageColors=[0.36 0.55 0.80; 0.00 0.27 0.53; 0.55 0.70 0.85; 0.85 0.42 0.10;
    0.60 0.60 0.60; 0.30 0.65 0.50; 0.75 0.55 0.80];
fingerNames={'A  Menique','B  Anular','C  Medio','D  Indice','E  Servo','F  Pulgar'};
channelColors=lines(8);

% ------------------------------------------------------------------ Estado
c0=time_llm_config(); running=false; stopRequested=false; closing=false;
usbBusy=false; myoValidationBusy=false; myoValidationText='';
llmProbeFuture=[]; llmProbeTimer=[]; llmProbeClock=[];
activeSession=[]; controlTimer=[]; activeOutputPath='';
signalBuffer=zeros(0,8); signalMaxSamples=5*c0.fs; samplesSeen=0;
windowEnds=zeros(0,1); windowIntent=zeros(0,1); windowConfidence=zeros(0,1);
lastSignalDraw=[]; lastHistoryDraw=[]; lastPerfDraw=[];
records=emptyRecords(); currentTarget=NaN; lastEventKey=''; events={};

fig=uifigure('Name','Agente integrado | Protesis de mano',...
    'Position',[30 30 1600 1000],'Color',bg,'CloseRequestFcn',@onClose);
fig.WindowState='maximized';
root=uigridlayout(fig,[2 1],'RowHeight',{74,'1x'},...
    'Padding',[0 0 0 0],'RowSpacing',0,'BackgroundColor',bg);

% ------------------------------------------------------------------ Cabecera
header=uigridlayout(root,[1 3],'ColumnWidth',{300,'1x',760},...
    'Padding',[12 6 16 6],'ColumnSpacing',16,'BackgroundColor',card);
header.Layout.Row=1;
logoPath=fullfile(base,'assets','logo-epn-alan-turing.png');
if isfile(logoPath)
    logo=uiimage(header,'ImageSource',logoPath,'ScaleMethod','fit',...
        'BackgroundColor',card,'AltText','Logo EPN y Laboratorio Alan Turing');
    logo.Layout.Column=1;
end
titleBox=uigridlayout(header,[2 1],'RowHeight',{30,20},...
    'Padding',[0 6 0 0],'RowSpacing',0,'BackgroundColor',card);
titleBox.Layout.Column=2;
ttl=uilabel(titleBox,'Text','Control mioelectrico de protesis de mano',...
    'FontSize',19,'FontWeight','bold','FontColor',navy); ttl.Layout.Row=1;
sub=uilabel(titleBox,'Text','Clasificador Time-LLM  ·  Agente LLM con herramientas  ·  Validacion local',...
    'FontSize',11,'FontColor',[0.65 0.31 0.02]); sub.Layout.Row=2;
pills=uigridlayout(header,[2 4],'RowHeight',{26,22},...
    'ColumnWidth',{'1x','1x','1x','1x'},'Padding',[0 4 0 4],...
    'RowSpacing',4,'ColumnSpacing',8,'BackgroundColor',card);
pills.Layout.Column=3;
headStatus=uilabel(pills,'Text','●  Listo para configurar','FontSize',13,...
    'FontWeight','bold','FontColor',navy,'HorizontalAlignment','right');
place(headStatus,1,[1 4]);
indicatorLlm=pill(pills,2,1,'LLM: sin comprobar');
indicatorSim=pill(pills,2,2,'Simulador: sin comprobar');
indicatorHardware=pill(pills,2,3,'Protesis: sin comprobar');
indicatorMyo=pill(pills,2,4,'Myo: desconectado');

tabs=uitabgroup(root,'SelectionChangedFcn',@onTabChanged); tabs.Layout.Row=2;
controlTab=uitab(tabs,'Title','◉  Control en vivo','BackgroundColor',bg);
serverTab=uitab(tabs,'Title','⚙  Servidor, niveles y protesis','BackgroundColor',bg);
signalTab=uitab(tabs,'Title','∿  Senales sEMG','BackgroundColor',bg);
historyTab=uitab(tabs,'Title','▤  Historial de la sesion','BackgroundColor',bg);
performanceTab=uitab(tabs,'Title','◷  Rendimiento','BackgroundColor',bg);

% ================================================================ CONTROL
ctl=uigridlayout(controlTab,[1 2],'ColumnWidth',{320,'1x'},...
    'Padding',[12 12 12 12],'ColumnSpacing',12,'BackgroundColor',bg);
sideRows={22,28,28,30,28, 12,22,28,28,28,28, 12,22,28,28,28,46, 12,22,42,36,32,32,'1x'};
side=uigridlayout(ctl,[numel(sideRows) 2],'RowHeight',sideRows,...
    'ColumnWidth',{112,'1x'},'Padding',[14 12 14 12],'RowSpacing',6,...
    'ColumnSpacing',8,'BackgroundColor',card,'Scrollable','on');
side.Layout.Column=1;
section(side,1,'FUENTE DE SENAL');
fieldLabel(side,2,'Fuente');
source=uidropdown(side,'Items',{'CSV o sesion grabada','MyoMex en vivo'},...
    'ItemsData',{'csv','myo_mex'},'Value',c0.source,...
    'ValueChangedFcn',@onSourceChanged); place(source,2,2);
csvField=uieditfield(side,'text','Value',c0.csv_file,...
    'Tooltip','CSV de un ensayo o carpeta de sesion'); place(csvField,3,[1 2]);
csvButtons=uigridlayout(side,[1 2],'ColumnWidth',{'1x','1x'},...
    'Padding',[0 0 0 0],'ColumnSpacing',6,'BackgroundColor',card);
place(csvButtons,4,[1 2]);
pickCsv=uibutton(csvButtons,'push','Text','Elegir CSV...',...
    'ButtonPushedFcn',@onPickCsv); place(pickCsv,1,1);
pickSession=uibutton(csvButtons,'push','Text','Elegir sesion...',...
    'ButtonPushedFcn',@onPickSession); place(pickSession,1,2);
fieldLabel(side,5,'Ciclos');
cycles=uieditfield(side,'numeric','Value',c0.max_cycles,...
    'Limits',[1 100000],'RoundFractionalValues','on'); place(cycles,5,2);

section(side,7,'DECISION');
fieldLabel(side,8,'Intencion');
modelName=uilabel(side,'Text','Clasificador Time-LLM (sEMG)',...
    'FontWeight','bold','FontColor',navy,'Tooltip',...
    'Adaptacion Time-LLM para intencion mioelectrica.'); place(modelName,8,2);
plannerItems={'validated','llm'};
plannerValue=c0.planner_mode;
fieldLabel(side,9,'Planificador');
planner=uidropdown(side,'Items',{'Validado (reglas)','LLM: apertura/cierre/flexion'},...
    'ItemsData',plannerItems,'Value',plannerValue,...
    'ValueChangedFcn',@onPlannerChanged); place(planner,9,2);
fieldLabel(side,10,'Confianza min.');
threshold=uieditfield(side,'numeric','Value',c0.min_confidence,...
    'Limits',[0 1]); place(threshold,10,2);
fieldLabel(side,11,'Votos seguidos');
voteCount=uieditfield(side,'numeric','Value',c0.required_votes,...
    'Limits',[1 10],'RoundFractionalValues','on'); place(voteCount,11,2);

section(side,13,'SEGURIDAD Y DESTINO');
fieldLabel(side,14,'Cierre max. (%)');
maxClosure=uieditfield(side,'numeric','Value',c0.max_closure_percent,...
    'Limits',[0 100],'RoundFractionalValues','on',...
    'ValueChangedFcn',@onSafetyChanged); place(maxClosure,14,2);
fieldLabel(side,15,'Velocidad (%/s)');
speedPercent=uieditfield(side,'numeric',...
    'Value',100*c0.speed_fraction_per_second,'Limits',[1 100]);
place(speedPercent,15,2);
fieldLabel(side,16,'Destino');
target=uidropdown(side,'Items',{'Simulador','Protesis fisica'},...
    'ItemsData',{'simulator','hardware'},'Value',c0.target); place(target,16,2);
safetyNote=uilabel(side,'Text','Tope blando por actuador: 0 % abierta → 100 % cerrada',...
    'FontColor',muted,'FontSize',11,'WordWrap','on'); place(safetyNote,17,[1 2]);

section(side,19,'ACCIONES');
startButton=uibutton(side,'push','Text','▶  Iniciar agente',...
    'BackgroundColor',navy,'FontColor',[1 1 1],'FontSize',14,...
    'FontWeight','bold','ButtonPushedFcn',@onStart); place(startButton,20,[1 2]);
stopButton=uibutton(side,'push','Text','■  Detener y guardar',...
    'BackgroundColor',red,'FontColor',[1 1 1],'FontWeight','bold',...
    'Enable','off','ButtonPushedFcn',@onStop); place(stopButton,21,[1 2]);
validateMyoButton=uibutton(side,'push','Text','Validar Myo','Tag','validateMyo',...
    'ButtonPushedFcn',@onValidateMyo); place(validateMyoButton,22,1);
centerSimulator=uibutton(side,'push','Text','Simulador al 50 %',...
    'ButtonPushedFcn',@(~,~) prepareSimulator(50)); place(centerSimulator,22,2);
openSimulatorHand=uibutton(side,'push','Text','Simulador a 0 %',...
    'Tooltip','Mano abierta: punto de partida para probar los niveles',...
    'ButtonPushedFcn',@(~,~) prepareSimulator(0)); place(openSimulatorHand,23,1);
openSimulator=uibutton(side,'push','Text','Abrir simulador 3D',...
    'ButtonPushedFcn',@onOpenSimulator); place(openSimulator,23,2);
modeNote=uilabel(side,'Text','',...
    'FontColor',muted,'FontSize',11,'WordWrap','on','VerticalAlignment','top');
place(modeNote,24,[1 2]);

dash=uigridlayout(ctl,[5 1],'RowHeight',{70,190,'1x',150,26},...
    'Padding',[0 0 0 0],'RowSpacing',10,'BackgroundColor',bg);
dash.Layout.Column=2;
kpiGrid=uigridlayout(dash,[1 6],'ColumnWidth',repmat({'1x'},1,6),...
    'Padding',[0 0 0 0],'ColumnSpacing',10,'BackgroundColor',bg);
kpiGrid.Layout.Row=1;
kpiCycles=kpi(kpiGrid,1,'Ciclos');
kpiMoves=kpi(kpiGrid,2,'Movimientos');
kpiHolds=kpi(kpiGrid,3,'Retenciones');
kpiLlm=kpi(kpiGrid,4,'Consultas LLM');
kpiCycleMs=kpi(kpiGrid,5,'Ciclo mediano');
[kpiExtra,kpiExtraCaption]=kpi(kpiGrid,6,'Acierto vs CSV');

cardsRow=uigridlayout(dash,[1 3],'ColumnWidth',{'1x','1x','1.35x'},...
    'Padding',[0 0 0 0],'ColumnSpacing',10,'BackgroundColor',bg);
cardsRow.Layout.Row=2;
intentCard=uigridlayout(cardsRow,[4 1],'RowHeight',{18,'1x',40,18},...
    'Padding',[14 10 14 10],'RowSpacing',4,'BackgroundColor',card);
caption(intentCard,1,'INTENCION DETECTADA (sEMG)');
intentLabel=uilabel(intentCard,'Text','—','FontSize',34,'FontWeight','bold',...
    'FontColor',[1 1 1],'BackgroundColor',intentColors(2,:),...
    'HorizontalAlignment','center'); intentLabel.Layout.Row=2;
confidenceGauge=uigauge(intentCard,'linear','Limits',[0 100],...
    'ScaleColors',[0.93 0.80 0.78; 0.86 0.93 0.86],...
    'ScaleColorLimits',[0 100*c0.min_confidence; 100*c0.min_confidence 100]);
confidenceGauge.Layout.Row=3;
votesLabel=uilabel(intentCard,'Text','Confianza — · votos 0',...
    'FontColor',muted,'FontSize',11); votesLabel.Layout.Row=4;

levelCard=uigridlayout(cardsRow,[4 1],'RowHeight',{18,'1x',22,20},...
    'Padding',[14 10 14 10],'RowSpacing',2,'BackgroundColor',card);
caption(levelCard,1,'NIVEL DE LA MANO (0 abierta · 100 cerrada)');
levelLabel=uilabel(levelCard,'Text','— %','FontSize',40,'FontWeight','bold',...
    'FontColor',navy,'HorizontalAlignment','center'); levelLabel.Layout.Row=2;
targetLabel=uilabel(levelCard,'Text','Objetivo: —','FontSize',14,...
    'FontWeight','bold','FontColor',orange,'HorizontalAlignment','center');
targetLabel.Layout.Row=3;
poseLabel=uilabel(levelCard,'Text','Sin telemetria','FontColor',muted,...
    'FontSize',11,'HorizontalAlignment','center'); poseLabel.Layout.Row=4;

toolCard=uigridlayout(cardsRow,[4 1],'RowHeight',{18,44,24,'1x'},...
    'Padding',[14 10 14 10],'RowSpacing',4,'BackgroundColor',card);
caption(toolCard,1,'LLAMADA DE HERRAMIENTA');
toolLabel=uilabel(toolCard,'Text','—','FontName','Consolas','FontSize',22,...
    'FontWeight','bold','FontColor',navy); toolLabel.Layout.Row=2;
toolSource=uilabel(toolCard,'Text','Sin decisiones todavia','FontSize',11,...
    'FontWeight','bold','FontColor',[1 1 1],'BackgroundColor',muted,...
    'HorizontalAlignment','center'); toolSource.Layout.Row=3;
toolReason=uilabel(toolCard,'Text','','FontColor',ink,'WordWrap','on',...
    'VerticalAlignment','top','FontSize',12); toolReason.Layout.Row=4;

plotsRow=uigridlayout(dash,[1 2],'ColumnWidth',{'0.85x','1.6x'},...
    'Padding',[0 0 0 0],'ColumnSpacing',10,'BackgroundColor',bg);
plotsRow.Layout.Row=3;
handAxes=panelAxes(plotsRow,1,'Dedos: cierre actual y objetivo');
handBars=barh(handAxes,1:6,zeros(1,6),0.62,'FaceColor','flat','EdgeColor','none');
handBars.CData=repmat(navy,6,1);
handAxes.YTick=1:6; handAxes.YTickLabel=fingerNames; handAxes.YDir='reverse';
handAxes.XLim=[0 100]; handAxes.YLim=[0.4 6.6]; xlabel(handAxes,'Cierre (%)');
grid(handAxes,'on'); handAxes.YGrid='off';
hold(handAxes,'on');
limitLine=xline(handAxes,c0.max_closure_percent,'--','Tope','Color',red,...
    'LabelVerticalAlignment','bottom','LineWidth',1.2);
targetLine=xline(handAxes,0,'-','Objetivo','Color',orange,'LineWidth',2,...
    'LabelVerticalAlignment','top','Visible','off');
hold(handAxes,'off');
timelineAxes=panelAxes(plotsRow,2,'Linea de tiempo: cierre, objetivo e intencion (ultimos 80 ciclos)');
[liveClosureLine,liveTargetLine,liveIntentLine]=timelinePlot(timelineAxes);

eventPanel=uipanel(dash,'Title','Eventos (solo cambios de decision)',...
    'FontWeight','bold','ForegroundColor',navy,'BackgroundColor',card,'BorderType','none');
eventPanel.Layout.Row=4;
eventBox=uitextarea(uigridlayout(eventPanel,[1 1],'Padding',[6 4 6 6],'BackgroundColor',card),...
    'Editable','off','FontName','Consolas','FontSize',12,...
    'Value',{'Los eventos apareceran aqui al iniciar el agente.'},...
    'BackgroundColor',[0.98 0.98 0.99]);
status=uilabel(dash,'Text','Configura el origen y pulsa Iniciar agente.',...
    'FontSize',13,'FontColor',navy); status.Layout.Row=5;

% ================================================================ SERVIDOR
remote=uigridlayout(serverTab,[2 2],'RowHeight',{'1x',34},...
    'ColumnWidth',{'1.25x','1x'},'Padding',[16 14 16 14],...
    'RowSpacing',10,'ColumnSpacing',12,'BackgroundColor',bg);
leftCol=uigridlayout(remote,[3 1],'RowHeight',{250,175,'1x'},'Padding',[0 0 0 0],...
    'RowSpacing',12,'BackgroundColor',bg); place(leftCol,1,1);
llmCard=cardGrid(leftCol,1,'Servidor LLM (tool calling)',[6 3],...
    {20,30,20,30,20,32},{'1.5x','1x',190});
fieldLabel(llmCard,1,'Proveedor y URL');
provider=uidropdown(llmCard,'Items',{'LM Studio','Ollama','API compatible'},...
    'ItemsData',{'lmstudio','ollama','custom'},'Value','lmstudio',...
    'ValueChangedFcn',@onProviderChanged); place(provider,2,1);
llmUrl=uieditfield(llmCard,'text','Value',c0.llm_url,...
    'ValueChangedFcn',@onLlmUrlChanged); place(llmUrl,2,2);
testLlm=uibutton(llmCard,'push','Text','Actualizar modelos','ButtonPushedFcn',@onTestLlm);
place(testLlm,2,3);
fieldLabel(llmCard,3,'Modelo');
modelList=uidropdown(llmCard,'Items',{'Escribe o actualiza modelos'},...
    'ItemsData',{'Escribe o actualiza modelos'},...
    'ValueChangedFcn',@onModelSelected); place(modelList,4,1);
llmModel=uieditfield(llmCard,'text','Value',c0.llm_model); place(llmModel,4,2);
llmProbeButton=uibutton(llmCard,'Text','Medir / preparar LLM',...
    'Tag','llmProbe','ButtonPushedFcn',@onProbeLlm); place(llmProbeButton,4,3);
fieldLabel(llmCard,5,'Tiempos maximos');
llmTimeoutBox=uigridlayout(llmCard,[1 4],'ColumnWidth',{80,'1x',90,'1x'},...
    'Padding',[0 0 0 0],'ColumnSpacing',6,'BackgroundColor',card);
place(llmTimeoutBox,6,[1 2]);
prepareLmsButton=uibutton(llmCard,'Text','Optimizar LM Studio',...
    'Tag','lmsPrepare','FontWeight','bold','ButtonPushedFcn',@onPrepareLms,...
    'Tooltip',['Carga el modelo elegido con contexto 2048, Flash Attention y cache KV en GPU, ' ...
    'y descarga los demas LLM (API REST de LM Studio 0.4+).']);
place(prepareLmsButton,6,3);
timeoutLabel=uilabel(llmTimeoutBox,'Text','HTTP (s)','FontColor',navy); place(timeoutLabel,1,1);
llmTimeout=uieditfield(llmTimeoutBox,'numeric',...
    'Value',c0.llm_timeout_s,'Limits',[0.5 60]); place(llmTimeout,1,2);
decisionLabel=uilabel(llmTimeoutBox,'Text','Decision (s)','FontColor',navy); place(decisionLabel,1,3);
llmDecisionTimeout=uieditfield(llmTimeoutBox,'numeric','Value',c0.llm_decision_timeout_s,...
    'Limits',[0.2 10]); place(llmDecisionTimeout,1,4);

levelsCard=cardGrid(leftCol,2,'Niveles de la mano (campo "task" del prompt)',[3 4],...
    {20,56,32},{'1.2x','1x','1x','1.1x'});
promptLabel=uilabel(levelsCard,'Text',['Con 0 y 100 la mano avanza mientras contraes y se detiene ' ...
    'al relajar (como el validado). Con niveles intermedios se detiene en cada uno.'],'FontColor',muted);
place(promptLabel,1,[1 4]);
prompt=uitextarea(levelsCard,'Value',cellstr(splitlines(string(c0.context_prompt))),...
    'FontSize',13,'ValueChangedFcn',@(~,~) refreshPromptPreview()); place(prompt,2,[1 4]);
presetContinuous=uibutton(levelsCard,'Text','Continuo: 0 / 100','FontWeight','bold',...
    'ButtonPushedFcn',@(~,~) setLevels([0 100])); place(presetContinuous,3,1);
preset3=uibutton(levelsCard,'Text','Paradas: 0 / 50 / 100',...
    'ButtonPushedFcn',@(~,~) setLevels([0 50 100])); place(preset3,3,2);
preset4=uibutton(levelsCard,'Text','Paradas: 0/33/66/100',...
    'ButtonPushedFcn',@(~,~) setLevels([0 33 66 100])); place(preset4,3,3);
preset5=uibutton(levelsCard,'Text','Paradas: 0/25/50/75/100',...
    'ButtonPushedFcn',@(~,~) setLevels([0 25 50 75 100])); place(preset5,3,4);

previewCard=cardGrid(leftCol,3,'Lo que recibe el LLM (vista previa en vivo)',[2 2],...
    {'1x',32},{'1x',200});
promptPreview=uitextarea(previewCard,'Editable','off','FontName','Consolas','FontSize',11,...
    'Value',{''},'BackgroundColor',[0.97 0.98 0.99]); place(promptPreview,1,[1 2]);
previewNote=uilabel(previewCard,'Text',['Instrucciones fijas (rol, reglas, ejemplos) + mensaje ' ...
    'del ciclo: intent, closure_mean y next_levels medidos, previous (resultado medido de la ' ...
    'decision anterior) y task. MATLAB valida cada llamada.'],...
    'FontColor',muted,'FontSize',11,'WordWrap','on'); place(previewNote,2,1);
showPromptButton=uibutton(previewCard,'Text','Abrir en ventana',...
    'FontWeight','bold','ButtonPushedFcn',@onShowPrompt,'Tooltip',...
    'Muestra la peticion completa en una ventana grande (util para capturas).');
place(showPromptButton,2,2);

rightCol=uigridlayout(remote,[2 1],'RowHeight',{120,'1x'},'Padding',[0 0 0 0],...
    'RowSpacing',12,'BackgroundColor',bg); place(rightCol,1,2);
simCard=cardGrid(rightCol,1,'Simulador 3D',[3 2],{20,30,22},{'1x',170});
fieldLabel(simCard,1,'URL del simulador');
simUrl=uieditfield(simCard,'text','Value',c0.endpoint,...
    'ValueChangedFcn',@onEndpointChanged); place(simUrl,2,1);
testSim=uibutton(simCard,'push','Text','Probar conexiones','ButtonPushedFcn',@onTestSim);
place(testSim,2,2);
simHint=uilabel(simCard,'Text','Docker: en simulator-prosthesis ejecute docker compose up -d',...
    'FontColor',muted,'FontSize',11); place(simHint,3,[1 2]);

hwCard=cardGrid(rightCol,2,'Protesis fisica (HTTP / USB)',[8 2],...
    {20,30,30,20,56,32,32,32},{'1x','1x'});
fieldLabel(hwCard,1,'Transporte y direccion');
hardwareMode=uidropdown(hwCard,'Items',{'HTTP','USB serial'},...
    'ItemsData',{'http','serial'},'Value',c0.hardware_mode,'Tag','hardwareTransport');
place(hardwareMode,2,1);
hardwareUrl=uieditfield(hwCard,'text','Value','',...
    'Placeholder','HTTP: URL | USB: COM13','Tag','hardwareAddress',...
    'ValueChangedFcn',@onEndpointChanged); place(hardwareUrl,2,2);
hardwareEnabled=uicheckbox(hwCard,'Text','Habilitar salida fisica',...
    'Value',false,'FontWeight','bold','FontColor',red); place(hardwareEnabled,3,[1 2]);
fingerTitle=uilabel(hwCard,'Text','Dedos que puede mover el agente','FontColor',muted);
place(fingerTitle,4,[1 2]);
fingerGrid=uigridlayout(hwCard,[2 3],'RowHeight',{24,24},...
    'ColumnWidth',{'1x','1x','1x'},'Padding',[0 0 0 0],'BackgroundColor',card);
place(fingerGrid,5,[1 2]);
fingerChecks=struct();
fingerBoxNames={'A menique','B anular','C medio','D indice','E servo','F pulgar'};
for fingerIndex=1:6
    initialKey=char('A'+fingerIndex-1);
    fingerChecks.(initialKey)=uicheckbox(fingerGrid,'Text',fingerBoxNames{fingerIndex},...
        'Value',false,'Tag',['hardwareFinger' initialKey]);
    if initialKey=='E', fingerChecks.(initialKey).Enable='off'; end
end
usbProbe=uibutton(hwCard,'Text','Leer USB / conectar','Tag','usbConnect',...
    'ButtonPushedFcn',@onUsbProbe); place(usbProbe,6,[1 2]);
usbZero=uibutton(hwCard,'Text','Ver feedback original','Tag','usbRead',...
    'ButtonPushedFcn',@onUsbRead); place(usbZero,7,[1 2]);
usbClear=uibutton(hwCard,'Text','Cerrar USB','Tag','usbDisconnect',...
    'ButtonPushedFcn',@onUsbDisconnect); place(usbClear,8,[1 2]);
serverStatus=uilabel(remote,'Text','Sin pruebas de conexion.','Tag','serverStatus',...
    'FontSize',13,'FontColor',navy,'BackgroundColor',card); place(serverStatus,2,[1 2]);

% ================================================================ SENALES
sig=uigridlayout(signalTab,[2 2],'RowHeight',{'1.5x','1x'},...
    'ColumnWidth',{'1.7x','1x'},'Padding',[12 12 12 12],...
    'RowSpacing',10,'ColumnSpacing',10,'BackgroundColor',bg);
stackAxes=panelAxes(sig,[1 1],'Ocho canales sEMG (ultimos 5 s, ganancia automatica)');
hold(stackAxes,'on');
rawLines=gobjects(1,8);
for plotIndex=1:8
    rawLines(plotIndex)=plot(stackAxes,nan,nan,'Color',channelColors(plotIndex,:),'LineWidth',0.8);
end
hold(stackAxes,'off');
stackAxes.YTick=1:8; stackAxes.YTickLabel=compose('CH%d',0:7);
stackAxes.YDir='reverse'; stackAxes.YLim=[0.3 8.7]; stackAxes.XLim=[-5 0];
xlabel(stackAxes,'Tiempo relativo (s)'); grid(stackAxes,'on');
gainLabel=text(stackAxes,-4.95,0.4,'','FontSize',10,'Color',muted,...
    'VerticalAlignment','top');

activationAxes=panelAxes(sig,[1 2],'Activacion por canal (RMS de la ultima ventana)');
activationBars=bar(activationAxes,0:7,zeros(1,8),0.7,'FaceColor','flat','EdgeColor','none');
activationBars.CData=channelColors;
activationAxes.XTick=0:7; activationAxes.XTickLabel=compose('CH%d',0:7);
ylabel(activationAxes,'RMS'); grid(activationAxes,'on'); activationAxes.XGrid='off';

envAxes=panelAxes(sig,[2 1],'Envolvente media y decision del clasificador por ventana');
yyaxis(envAxes,'left');
aggregateLine=plot(envAxes,nan,nan,'Color',navy,'LineWidth',1.6);
ylabel(envAxes,'RMS medio'); envAxes.YColor=navy;
yyaxis(envAxes,'right');
hold(envAxes,'on');
windowMarkers=gobjects(1,3);
for intentIndex=1:3
    windowMarkers(intentIndex)=scatter(envAxes,nan,nan,46,intentColors(intentIndex,:),...
        'filled','s','DisplayName',intentShort{intentIndex});
end
hold(envAxes,'off');
envAxes.YLim=[-1.5 1.5]; envAxes.YTick=[-1 0 1];
envAxes.YTickLabel=intentShort; envAxes.YColor=muted;
envAxes.XLim=[-5 0]; xlabel(envAxes,'Tiempo relativo (s)'); grid(envAxes,'on');
legend(envAxes,windowMarkers,'Location','northwest','Orientation','horizontal');

signalInfo=uigridlayout(sig,[5 2],'RowHeight',{20,'1x','1x','1x',34},...
    'ColumnWidth',{'1x','1x'},'Padding',[14 10 14 10],'RowSpacing',6,...
    'ColumnSpacing',10,'BackgroundColor',card); place(signalInfo,2,2);
infoCaption=caption(signalInfo,1,'VENTANA ACTUAL (40 muestras · 200 ms)');
infoCaption.Layout.Column=[1 2];
sigMav=miniStat(signalInfo,2,1,'MAV');
sigRms=miniStat(signalInfo,2,2,'RMS medio');
sigIntent=miniStat(signalInfo,3,1,'Clasificador');
sigConf=miniStat(signalInfo,3,2,'Confianza');
sigWindows=miniStat(signalInfo,4,1,'Ventanas recibidas');
sigTopChannel=miniStat(signalInfo,4,2,'Canal mas activo');
sigNote=uilabel(signalInfo,'Text',['Solo visualizacion: el clasificador recibe la ' ...
    'senal normalizada de entrenamiento, no las envolventes.'],...
    'FontColor',muted,'FontSize',10,'WordWrap','on');
place(sigNote,5,[1 2]);

% ================================================================ HISTORIAL
hist=uigridlayout(historyTab,[4 1],'RowHeight',{36,70,'1.3x','1x'},...
    'Padding',[12 12 12 12],'RowSpacing',10,'BackgroundColor',bg);
histTop=uigridlayout(hist,[1 4],'ColumnWidth',{'1x',170,170,170},...
    'Padding',[0 0 0 0],'ColumnSpacing',8,'BackgroundColor',bg); histTop.Layout.Row=1;
logPath=uilabel(histTop,'Text',['Salida: ' c0.output_csv],'FontColor',navy,...
    'FontWeight','bold'); place(logPath,1,1);
loadLog=uibutton(histTop,'push','Text','Cargar ultimo CSV',...
    'ButtonPushedFcn',@onLoadLog); place(loadLog,1,2);
loadAnyLog=uibutton(histTop,'push','Text','Cargar otro CSV...',...
    'ButtonPushedFcn',@onLoadAnyLog); place(loadAnyLog,1,3);
openFolder=uibutton(histTop,'push','Text','Abrir carpeta logs',...
    'ButtonPushedFcn',@onOpenLogs); place(openFolder,1,4);
histKpis=uigridlayout(hist,[1 6],'ColumnWidth',repmat({'1x'},1,6),...
    'Padding',[0 0 0 0],'ColumnSpacing',10,'BackgroundColor',bg); histKpis.Layout.Row=2;
hkCycles=kpi(histKpis,1,'Ciclos');
hkMoves=kpi(histKpis,2,'Movimientos / retenciones');
hkChanges=kpi(histKpis,3,'Cambios de direccion');
hkLlm=kpi(histKpis,4,'Consultas LLM');
hkReuse=kpi(histKpis,5,'Objetivos reutilizados');
hkAccuracy=kpi(histKpis,6,'Acierto vs consigna');
histAxes=panelAxes(hist,[3 1],'Sesion completa: cierre, objetivo e intencion');
[histClosureLine,histTargetLine,histIntentLine]=timelinePlot(histAxes);
histBottom=uigridlayout(hist,[1 3],'ColumnWidth',{'1x','1x','1.2x'},...
    'Padding',[0 0 0 0],'ColumnSpacing',10,'BackgroundColor',bg); histBottom.Layout.Row=4;
confAxes=panelAxes(histBottom,[1 1],'Matriz de confusion (consigna CSV vs clasificador)');
confImage=imagesc(confAxes,zeros(3));
colormap(confAxes,[linspace(1,0,64)' linspace(1,0.27,64)' linspace(1,0.53,64)']);
confAxes.XTick=1:3; confAxes.YTick=1:3; confAxes.XTickLabel=intentShort; confAxes.YTickLabel=intentShort;
xlabel(confAxes,'Predicho'); ylabel(confAxes,'Consigna'); axis(confAxes,'image');
confText=gobjects(3,3);
for rowIndex=1:3
    for colIndex=1:3
        confText(rowIndex,colIndex)=text(confAxes,colIndex,rowIndex,'0',...
            'HorizontalAlignment','center','FontWeight','bold','FontSize',13);
    end
end
confEmptyLabel=text(confAxes,2,2,{'Sin consigna en esta sesion.','Con Myo en vivo no se conoce','el gesto real: la matriz solo','aplica al reproducir CSV.'},...
    'HorizontalAlignment','center','FontSize',12,'Color',muted,'BackgroundColor',card,...
    'Margin',8,'Visible','off');
toolAxes=panelAxes(histBottom,[1 2],'Herramientas usadas (ciclos)');
toolBars=barh(toolAxes,1:4,zeros(1,4),0.6,'FaceColor','flat','EdgeColor','none');
toolBars.CData=[intentColors(3,:); intentColors(1,:); orange; intentColors(2,:)];
toolAxes.YTick=1:4; toolAxes.YTickLabel={'cierre()','apertura()','flexion(grado)','mantener_posicion()'};
toolAxes.YDir='reverse'; xlabel(toolAxes,'Ciclos'); grid(toolAxes,'on'); toolAxes.YGrid='off';
histEventPanel=uipanel(histBottom,'Title','Eventos de la sesion',...
    'FontWeight','bold','ForegroundColor',navy,'BackgroundColor',card,'BorderType','none');
histEventPanel.Layout.Column=3;
histEventBox=uitextarea(uigridlayout(histEventPanel,[1 1],'Padding',[6 4 6 6],'BackgroundColor',card),...
    'Editable','off','FontName','Consolas','FontSize',11,'Value',{''},...
    'BackgroundColor',[0.98 0.98 0.99]);

% ================================================================ RENDIMIENTO
perf=uigridlayout(performanceTab,[3 2],'RowHeight',{70,'1.2x','1x'},...
    'ColumnWidth',{'1.5x','1x'},'Padding',[12 12 12 12],...
    'RowSpacing',10,'ColumnSpacing',10,'BackgroundColor',bg);
perfKpis=uigridlayout(perf,[1 6],'ColumnWidth',repmat({'1x'},1,6),...
    'Padding',[0 0 0 0],'ColumnSpacing',10,'BackgroundColor',bg); place(perfKpis,1,[1 2]);
pkCycle=kpi(perfKpis,1,'Ciclo mediano');
pkCycle95=kpi(perfKpis,2,'Ciclo p95');
pkInference=kpi(perfKpis,3,'Inferencia mediana');
pkLlm=kpi(perfKpis,4,'LLM mediano (consultas)');
pkLate=kpi(perfKpis,5,'Ciclos > periodo');
pkLoad=kpi(perfKpis,6,'Carga del modelo');
stackedAxes=panelAxes(perf,[2 1],'Tiempo por etapa en cada ciclo (ultimos 100, sin carga del modelo)');
stageBars=gobjects(0);
xlabel(stackedAxes,'Ciclo'); ylabel(stackedAxes,'ms'); grid(stackedAxes,'on');
medianAxes=panelAxes(perf,[2 2],'Mediana y p95 por etapa');
medianBars=barh(medianAxes,1:7,zeros(1,7),0.6,'FaceColor','flat','EdgeColor','none');
medianBars.CData=stageColors;
hold(medianAxes,'on');
p95Markers=plot(medianAxes,zeros(1,7),1:7,'k|','MarkerSize',14,'LineWidth',2);
hold(medianAxes,'off');
medianAxes.YTick=1:7; medianAxes.YTickLabel=stageNames; medianAxes.YDir='reverse';
xlabel(medianAxes,'ms  (barra: mediana · marca: p95)'); grid(medianAxes,'on'); medianAxes.YGrid='off';
totalAxes=panelAxes(perf,[3 1],'Duracion total del ciclo');
totalLine=plot(totalAxes,nan,nan,'-','Color',navy,'LineWidth',1.4);
hold(totalAxes,'on');
llmPoints=plot(totalAxes,nan,nan,'o','Color',orange,'MarkerFaceColor',orange,'MarkerSize',5);
yline(totalAxes,1000*c0.period_s,'--','Periodo','Color',red);
hold(totalAxes,'off');
xlabel(totalAxes,'Ciclo'); ylabel(totalAxes,'ms'); grid(totalAxes,'on');
legend(totalAxes,[totalLine llmPoints],{'Ciclo completo','Ciclo con consulta LLM'},'Location','northwest');
llmAxes=panelAxes(perf,[3 2],'Latencia de las consultas LLM');
llmHistogram=histogram(llmAxes,[],'FaceColor',orange,'EdgeColor','none');
xlabel(llmAxes,'ms'); ylabel(llmAxes,'Consultas'); grid(llmAxes,'on');
timingSummary=text(llmAxes,0.98,0.95,'Sin consultas LLM','Units','normalized',...
    'HorizontalAlignment','right','VerticalAlignment','top','Color',muted);

onPlannerChanged([],[]);
onSafetyChanged([],[]);
refreshPromptPreview();
queueModels();
onTestSim([],[]);

% ======================================================= Callbacks: sesion
    function onStart(~,~)
        if running, return; end
        if ~isempty(llmProbeFuture), status.Text='Espere el resultado de Medir / preparar LLM.'; return; end
        if myoValidationBusy, status.Text='Espere a que termine Validar Myo.'; return; end
        if usbBusy, showUsbStatus('Espere a que termine la operacion USB antes de iniciar el agente.'); return; end
        c=readUiConfig();
        running=true; stopRequested=false;
        activeOutputPath=c.output_csv;
        resetLiveViews();
        setEditing(false);
        headStatus.Text='●  Agente en ejecucion'; headStatus.FontColor=green;
        status.Text='Iniciando fuente, modelo y telemetria...';
        try
            activeSession=agent_control_session(c);
            updateMyoIndicator();
            if strcmp(c.target,'simulator')
                paintIndicator(indicatorSim,'Simulador','OK',true);
            else
                paintIndicator(indicatorHardware,'Protesis','OK',true);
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
        setEditing(true);
        headStatus.Text='●  Agente detenido'; headStatus.FontColor=navy;
        if ~isempty(runError)
            status.Text=['Error: ' runError.message];
            serverStatus.Text=status.Text;
            status.Tooltip=getReport(runError,'extended','hyperlinks','off');
            headStatus.Text='●  Error en la sesion'; headStatus.FontColor=red;
            if strcmp(target.Value,'hardware')
                paintIndicator(indicatorHardware,'Protesis','Sesion interrumpida; reconectar',false);
            end
            warning('Agente:RunFailed','%s',runError.message);
        elseif ~isempty(r)
            moves=sum(isMove(records.tool));
            verb='Sesion terminada'; if wasStopped, verb='Detenido'; end
            status.Text=sprintf('%s: %d ciclos, %d movimientos, %d retenciones. CSV: %s',...
                verb,height(r),moves,numel(records.tool)-moves,activeOutputPath);
            logPath.Text=['Salida: ' activeOutputPath];
            verdict=readVerdict(activeOutputPath);
            if ~isempty(verdict)
                status.Text=[verdict '  ·  ' status.Text];
                logPath.Text=[verdict '  ·  ' activeOutputPath];
                if startsWith(verdict,'NO FUNCIONA'), headStatus.FontColor=red;
                elseif startsWith(verdict,'FUNCIONA CON'), headStatus.FontColor=orange;
                else, headStatus.FontColor=green; end
                headStatus.Text=['●  ' extractBefore([verdict ':'],':')];
            end
            renderHistory(); renderPerformance();
        end
        if closing, delete(fig); end
    end

    function onCycle(s)
        if ~isvalid(fig), return; end
        updateMyoIndicator();
        closure=closureVector(s.positions,s.limits);
        args=struct(); if isfield(s,'arguments'), args=s.arguments; end
        applied=0; if isfield(s,'applied'), applied=s.applied; end
        latched=isfield(s,'latched') && s.latched;
        currentTarget=targetFromCall(s.tool,args,currentTarget);
        llmMs=0; if isfield(s,'llm_ms') && isfinite(s.llm_ms), llmMs=s.llm_ms; end
        rec=struct('cycle',s.cycle,'prediction',s.prediction,...
            'expected',s.expected_direction,'confidence',s.confidence,...
            'applied',applied,'tool',string(s.tool),'reason',string(s.reason),...
            'call',string(describeCall(s.tool,args)),'closure',mean(closure),...
            'target',currentTarget,'latched',latched,'llm_ms',llmMs,...
            'cycle_ms',s.cycle_ms,'model_load_ms',s.model_load_ms,...
            'stages',stageVector(s));
        records=appendRecord(records,rec);
        if isfield(s,'raw') && ~isempty(s.raw)
            raw=double(s.raw);
            signalBuffer=[signalBuffer;raw];
            samplesSeen=samplesSeen+size(raw,1);
            windowEnds(end+1,1)=samplesSeen; windowIntent(end+1,1)=s.prediction;
            windowConfidence(end+1,1)=s.confidence;
            if size(signalBuffer,1)>signalMaxSamples
                signalBuffer=signalBuffer(end-signalMaxSamples+1:end,:);
            end
            keep=windowEnds>samplesSeen-signalMaxSamples;
            windowEnds=windowEnds(keep); windowIntent=windowIntent(keep);
            windowConfidence=windowConfidence(keep);
            if tabs.SelectedTab==signalTab && ...
                    (isempty(lastSignalDraw) || toc(lastSignalDraw)>=0.3)
                renderSignals();
            end
        end
        renderDashboard(s,closure,args,applied,latched,llmMs);
        logEvent(s,args,applied,latched,llmMs);
        if tabs.SelectedTab==historyTab && (isempty(lastHistoryDraw) || toc(lastHistoryDraw)>=1)
            renderHistory();
        end
        if tabs.SelectedTab==performanceTab && (isempty(lastPerfDraw) || toc(lastPerfDraw)>=1)
            renderPerformance();
        end
    end

% ======================================================= Dibujo: control
    function renderDashboard(s,closure,args,applied,latched,llmMs)
        index=s.prediction+2;
        intentLabel.Text=intentNames{index};
        intentLabel.BackgroundColor=intentColors(index,:);
        confidenceGauge.Value=100*s.confidence;
        votes=0; if isfield(s,'votes'), votes=s.votes; end
        authorization='retenida';
        if applied~=0, authorization='autorizada'; end
        votesLabel.Text=sprintf('Confianza %.2f (min %.2f) · votos %d/%d · %s',...
            s.confidence,threshold.Value,min(votes,voteCount.Value),voteCount.Value,authorization);
        level=mean(closure);
        levelLabel.Text=sprintf('%.0f %%',level);
        if isfinite(currentTarget)
            targetLabel.Text=sprintf('Objetivo: %.0f %%',currentTarget);
            targetLine.Value=currentTarget; targetLine.Visible='on';
            if abs(level-currentTarget)<=2, poseLabel.Text='Objetivo alcanzado';
            elseif strcmp(s.frame,'S'), poseLabel.Text='Retenida';
            else, poseLabel.Text='Moviendo hacia el objetivo'; end
        else
            targetLabel.Text='Objetivo: —'; targetLine.Visible='off';
            poseLabel.Text='Sin objetivo';
        end
        handBars.YData=closure;
        barColors=repmat(navy,6,1);
        if strcmp(target.Value,'hardware')
            for fingerPosition=1:6
                if ~fingerChecks.(char('A'+fingerPosition-1)).Value
                    barColors(fingerPosition,:)=[0.78 0.80 0.84];
                end
            end
        end
        handBars.CData=barColors;
        toolLabel.Text=describeCall(s.tool,args);
        [sourceText,sourceColor]=decisionSource(s.reason,latched,llmMs);
        toolSource.Text=sourceText; toolSource.BackgroundColor=sourceColor;
        toolReason.Text=char(s.reason);
        renderTimeline(liveClosureLine,liveTargetLine,liveIntentLine,timelineAxes,80);
        n=numel(records.tool); moves=sum(isMove(records.tool));
        kpiCycles.Text=sprintf('%d',n);
        kpiMoves.Text=sprintf('%d',moves);
        kpiHolds.Text=sprintf('%d',n-moves);
        kpiLlm.Text=sprintf('%d',sum(records.llm_ms>0));
        kpiCycleMs.Text=sprintf('%.0f ms',median(records.cycle_ms(max(1,n-49):n)));
        if strcmp(source.Value,'myo_mex')
            kpiExtraCaption.Text='MAV SEMG';
            kpiExtra.Text=sprintf('%.4f',s.emg_mav);
        else
            valid=isfinite(records.expected) & records.expected~=0;
            if any(valid)
                kpiExtra.Text=sprintf('%.0f %%',100*mean(records.prediction(valid)==records.expected(valid)));
            else
                kpiExtra.Text='—';
            end
        end
        statusText=sprintf('Ciclo %d · %s · %s',s.cycle,intentShort{index},char(s.reason));
        if isfield(s,'expected_direction') && isfinite(s.expected_direction)
            statusText=sprintf('%s · consigna CSV: %s',statusText,intentShort{s.expected_direction+2});
        end
        status.Text=sprintf('%s · ensayo %s (%d)',statusText,char(s.trial_id),s.trial_cycle);
    end

    function logEvent(s,args,applied,latched,llmMs)
        reasonClass=regexprep(char(s.reason),'[\d\.]+','#');
        if latched, reasonClass='latched'; end
        key=sprintf('%s|%d|%s',char(s.tool),applied,reasonClass);
        if strcmp(key,lastEventKey), return; end
        lastEventKey=key;
        stamp=char(datetime('now','Format','HH:mm:ss'));
        llmText='';
        if llmMs>0, llmText=sprintf(' · LLM %.0f ms',llmMs); end
        entry=sprintf('%s  c%04d  %-6s → %-20s%s · %s',stamp,s.cycle,...
            intentShort{s.prediction+2},describeCall(s.tool,args),llmText,char(s.reason));
        events=[{entry};events];
        if numel(events)>300, events=events(1:300); end
        eventBox.Value=events(1:min(60,numel(events)));
    end

    function renderTimeline(closureLine,targetStairs,intentStairs,axesHandle,lastCount)
        n=numel(records.cycle);
        if n==0
            set(closureLine,'XData',nan,'YData',nan);
            set(targetStairs,'XData',nan,'YData',nan);
            set(intentStairs,'XData',nan,'YData',nan);
            return
        end
        if isinf(lastCount), first=1; else, first=max(1,n-lastCount+1); end
        x=records.cycle(first:n);
        set(closureLine,'XData',x,'YData',records.closure(first:n));
        set(targetStairs,'XData',x,'YData',records.target(first:n));
        set(intentStairs,'XData',x,'YData',records.applied(first:n));
        if numel(x)>1, axesHandle.XLim=[x(1) max(x(end),x(1)+1)]; end
    end

% ======================================================= Dibujo: senales
    function renderSignals()
        if isempty(signalBuffer), return; end
        n=size(signalBuffer,1);
        displayIndex=1:2:n; if displayIndex(end)~=n, displayIndex=[displayIndex,n]; end
        timeAxis=(displayIndex(:)-n)/c0.fs;
        peak=max(abs(signalBuffer(:))); gain=0.45/max(peak,1e-3);
        for traceIndex=1:8
            set(rawLines(traceIndex),'XData',timeAxis,...
                'YData',traceIndex-gain*signalBuffer(displayIndex,traceIndex));
        end
        gainLabel.String=sprintf('ganancia ×%.1f · pico %.3f',gain,peak);
        lastWindow=signalBuffer(max(1,n-c0.window_samples+1):n,:);
        rmsChannel=sqrt(mean(lastWindow.^2,1));
        activationBars.YData=rmsChannel;
        activationAxes.YLim=[0 max(0.05,1.15*max(rmsChannel))];
        envelope=sqrt(movmean(signalBuffer.^2,round(0.1*c0.fs),1));
        meanEnvelope=mean(envelope(displayIndex,:),2);
        set(aggregateLine,'XData',timeAxis,'YData',meanEnvelope);
        yyaxis(envAxes,'left');
        envAxes.YLim=[0 max(0.02,1.2*max(meanEnvelope))];
        windowTimes=(windowEnds-samplesSeen-c0.window_samples/2)/c0.fs;
        for markerIndex=1:3
            mask=windowIntent==markerIndex-2;
            if any(mask)
                set(windowMarkers(markerIndex),'XData',windowTimes(mask),...
                    'YData',windowIntent(mask),'SizeData',20+60*windowConfidence(mask));
            else
                set(windowMarkers(markerIndex),'XData',nan,'YData',nan,'SizeData',46);
            end
        end
        sigMav.Text=sprintf('%.4f',mean(abs(lastWindow(:))));
        sigRms.Text=sprintf('%.4f',mean(rmsChannel));
        if ~isempty(windowIntent)
            sigIntent.Text=intentShort{windowIntent(end)+2};
            sigIntent.FontColor=intentColors(windowIntent(end)+2,:);
            sigConf.Text=sprintf('%.2f',windowConfidence(end));
        end
        sigWindows.Text=sprintf('%d',round(samplesSeen/c0.window_samples));
        [~,top]=max(rmsChannel); sigTopChannel.Text=sprintf('CH%d',top-1);
        lastSignalDraw=tic;
    end

% ======================================================= Dibujo: historial
    function renderHistory()
        lastHistoryDraw=tic;
        n=numel(records.cycle);
        moves=sum(isMove(records.tool));
        hkCycles.Text=sprintf('%d',n);
        hkMoves.Text=sprintf('%d / %d',moves,n-moves);
        nonzero=records.applied(records.applied~=0);
        hkChanges.Text=sprintf('%d',sum(diff(nonzero)~=0));
        hkLlm.Text=sprintf('%d',sum(records.llm_ms>0));
        hkReuse.Text=sprintf('%d',sum(records.latched));
        valid=isfinite(records.expected) & records.expected~=0;
        if any(valid)
            hits=sum(records.prediction(valid)==records.expected(valid));
            hkAccuracy.Text=sprintf('%.0f %% (%d/%d)',100*hits/sum(valid),hits,sum(valid));
        else
            hkAccuracy.Text='—';
        end
        renderTimeline(histClosureLine,histTargetLine,histIntentLine,histAxes,inf);
        counts=zeros(3);
        known=find(isfinite(records.expected));
        for knownIndex=known(:)'
            rowValue=records.expected(knownIndex)+2; colValue=records.prediction(knownIndex)+2;
            counts(rowValue,colValue)=counts(rowValue,colValue)+1;
        end
        confImage.CData=counts; confAxes.CLim=[0 max(1,max(counts(:)))];
        if isempty(known), confEmptyLabel.Visible='on'; else, confEmptyLabel.Visible='off'; end
        for cellRow=1:3
            for cellCol=1:3
                value=counts(cellRow,cellCol);
                confText(cellRow,cellCol).String=sprintf('%d',value);
                if value>0.55*max(1,max(counts(:))), confText(cellRow,cellCol).Color=[1 1 1];
                else, confText(cellRow,cellCol).Color=ink; end
            end
        end
        calls=records.call;
        toolBars.YData=[sum(startsWith(calls,"cierre")),sum(startsWith(calls,"apertura")),...
            sum(startsWith(calls,"flexion")),sum(startsWith(calls,"mantener"))];
        if isempty(events), histEventBox.Value={''}; else, histEventBox.Value=events; end
    end

% ======================================================= Dibujo: rendimiento
    function renderPerformance()
        lastPerfDraw=tic;
        n=numel(records.cycle);
        if n==0, return; end
        first=max(1,n-99); x=records.cycle(first:n);
        stages=records.stages(first:n,:); stages(~isfinite(stages))=0;
        if ~isempty(stageBars), delete(stageBars(isgraphics(stageBars))); end
        hold(stackedAxes,'on');
        stageBars=bar(stackedAxes,x,stages,'stacked','EdgeColor','none','BarWidth',1);
        for stageIndex=1:numel(stageBars)
            stageBars(stageIndex).FaceColor=stageColors(stageIndex,:);
            stageBars(stageIndex).DisplayName=stageNames{stageIndex};
        end
        if isempty(findobj(stackedAxes,'Type','ConstantLine'))
            yline(stackedAxes,1000*c0.period_s,'--','Periodo de control','Color',red);
        end
        hold(stackedAxes,'off');
        stackedAxes.XLim=[x(1)-0.5 x(end)+0.5];
        legend(stackedAxes,stageBars,'Location','northoutside','Orientation','horizontal','NumColumns',7);
        valid=records.stages(all(isfinite(records.stages),2),:);
        if size(valid,1)>1, valid=valid(2:end,:); end % el primer ciclo incluye el arranque
        medians=median(valid,1); p95=percentile(valid,95);
        medianBars.YData=medians; p95Markers.XData=p95;
        medianAxes.XLim=[0 max([10 1.1*p95(isfinite(p95))])];
        set(totalLine,'XData',records.cycle,'YData',records.cycle_ms);
        withLlm=records.llm_ms>0;
        if any(withLlm)
            set(llmPoints,'XData',records.cycle(withLlm),'YData',records.cycle_ms(withLlm));
        else
            set(llmPoints,'XData',nan,'YData',nan);
        end
        cycleTimes=records.cycle_ms(2:end); if isempty(cycleTimes), cycleTimes=records.cycle_ms; end
        pkCycle.Text=sprintf('%.0f ms',median(cycleTimes));
        pkCycle95.Text=sprintf('%.0f ms',percentile(cycleTimes,95));
        pkInference.Text=sprintf('%.0f ms',medians(2));
        pkLate.Text=sprintf('%.0f %%',100*mean(cycleTimes>1000*c0.period_s));
        pkLoad.Text=sprintf('%.1f s',max(records.model_load_ms)/1000);
        llmTimes=records.llm_ms(withLlm);
        if isempty(llmTimes)
            pkLlm.Text='—'; llmHistogram.Data=[];
            timingSummary.String='Sin consultas LLM en esta sesion';
        else
            pkLlm.Text=sprintf('%.0f ms',median(llmTimes));
            llmHistogram.Data=llmTimes;
            timingSummary.String=sprintf('n = %d · mediana %.0f ms · p95 %.0f ms',...
                numel(llmTimes),median(llmTimes),percentile(llmTimes,95));
        end
    end

% ======================================================= Registros
    function r=emptyRecords()
        r=struct('cycle',zeros(0,1),'prediction',zeros(0,1),'expected',zeros(0,1),...
            'confidence',zeros(0,1),'applied',zeros(0,1),'tool',strings(0,1),...
            'reason',strings(0,1),'call',strings(0,1),'closure',zeros(0,1),...
            'target',zeros(0,1),'latched',false(0,1),'llm_ms',zeros(0,1),...
            'cycle_ms',zeros(0,1),'model_load_ms',zeros(0,1),'stages',zeros(0,7));
    end

    function r=appendRecord(r,rec)
        names=fieldnames(rec);
        for nameIndex=1:numel(names)
            name=names{nameIndex};
            if strcmp(name,'stages'), r.stages(end+1,:)=rec.stages;
            else, r.(name)(end+1,1)=rec.(name); end
        end
    end

    function values=stageVector(s)
        values=nan(1,7);
        for fieldIndex=1:7
            if isfield(s,stageFields{fieldIndex}), values(fieldIndex)=s.(stageFields{fieldIndex}); end
        end
    end

    function resetLiveViews()
        records=emptyRecords(); currentTarget=NaN; lastEventKey=''; events={};
        signalBuffer=zeros(0,8); samplesSeen=0; lastSignalDraw=[];
        windowEnds=zeros(0,1); windowIntent=zeros(0,1); windowConfidence=zeros(0,1);
        for resetIndex=1:8, set(rawLines(resetIndex),'XData',nan,'YData',nan); end
        set(aggregateLine,'XData',nan,'YData',nan);
        for markerIndex=1:3, set(windowMarkers(markerIndex),'XData',nan,'YData',nan); end
        eventBox.Value={'Esperando el primer ciclo...'};
        intentLabel.Text='—'; intentLabel.BackgroundColor=intentColors(2,:);
        toolLabel.Text='—'; toolReason.Text=''; toolSource.Text='Sin decisiones todavia';
        toolSource.BackgroundColor=muted; targetLabel.Text='Objetivo: —';
        targetLine.Visible='off'; levelLabel.Text='— %';
        confidenceGauge.Value=0; votesLabel.Text='Confianza — · votos 0';
        poseLabel.Text='Esperando el primer ciclo';
        kpiLabels=[kpiCycles kpiMoves kpiHolds kpiLlm kpiCycleMs kpiExtra];
        for kpiIndex=1:numel(kpiLabels), kpiLabels(kpiIndex).Text='—'; end
        kpiExtraCaption.Text='ACIERTO VS CSV';
        renderTimeline(liveClosureLine,liveTargetLine,liveIntentLine,timelineAxes,80);
    end

    function setEditing(enabled)
        value='off'; if enabled, value='on'; end
        maxClosure.Editable=value; speedPercent.Editable=value; voteCount.Editable=value;
        threshold.Editable=value; cycles.Editable=value; csvField.Editable=value;
        hardwareMode.Enable=value; hardwareUrl.Editable=value; hardwareEnabled.Enable=value;
        source.Enable=value; planner.Enable=value; target.Enable=value;
        pickCsv.Enable=value; pickSession.Enable=value;
        usbProbe.Enable=value; usbZero.Enable=value; usbClear.Enable=value;
        for fingerKey='ABCDF', fingerChecks.(fingerKey).Enable=value; end
        startButton.Enable=value; validateMyoButton.Enable=value;
        llmProbeButton.Enable=value; centerSimulator.Enable=value; prepareLmsButton.Enable=value;
        openSimulatorHand.Enable=value;
        showPromptButton.Enable=value;
        for presetButton=[presetContinuous preset3 preset4 preset5], presetButton.Enable=value; end
        if enabled, stopButton.Enable='off'; else, stopButton.Enable='on'; end
    end

% ======================================================= Configuracion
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

    function previewLines=promptPreviewLines()
        % Peticion real (misma funcion que usa el agente) para dos casos tipicos.
        c=readUiConfig(); c.planner_mode='llm';
        c.target='simulator'; % todos los dedos, solo para la vista previa
        openHand=struct(); halfHand=struct();
        for key='ABCDEF'
            bound=c.hardware_limits.(key);
            openHand.limits.(key)=struct('min',bound(1),'max',bound(2));
            openHand.actuator_positions.(key)=bound(1);
            halfHand.limits.(key)=openHand.limits.(key);
            halfHand.actuator_positions.(key)=round(mean(bound));
        end
        closeBody=agent_llm_request(1,0.9,openHand,c);
        withFeedback=c; % ejemplo: el cierre anterior se detuvo al 50 % porque el usuario relajo
        withFeedback.llm_feedback=struct('decision','cierre()','target_pct',min(100,c.max_closure_percent),...
            'closure_pct',50,'reached',false);
        openBody=agent_llm_request(-1,0.9,halfHand,withFeedback);
        toolText=@(body) strjoin(cellfun(@(item) sprintf('  - %s  %s',...
            item.function.name,jsonencode(item.function.parameters)),...
            body.tools,'UniformOutput',false),newline);
        previewText={'=== 1. INSTRUCCIONES (system, iguales en cada consulta) ===',...
            closeBody.messages{1}.content,'',...
            '=== 2. MENSAJE DEL CICLO - ejemplo: intencion CERRAR, mano abierta (0 %) ===',...
            closeBody.messages{2}.content,'Herramientas ofrecidas:',toolText(closeBody),'',...
            '=== 3. MENSAJE DEL CICLO - ejemplo: intencion ABRIR, mano a la mitad, con retroalimentacion del cierre anterior ===',...
            openBody.messages{2}.content,'Herramientas ofrecidas:',toolText(openBody),'',...
            sprintf('=== Parametros: modelo %s, temperature %g, max_tokens %d ===',...
            closeBody.model,closeBody.temperature,closeBody.max_tokens)};
        previewLines=splitlines(string(strjoin(previewText,newline)));
    end

    function refreshPromptPreview()
        try
            promptPreview.Value=promptPreviewLines();
        catch err
            promptPreview.Value={['No se pudo generar la vista previa: ' err.message]};
        end
    end

    function onShowPrompt(~,~)
        try
            previewLines=promptPreviewLines();
            preview=uifigure('Name','Prompt enviado al LLM','Position',[120 80 980 760],'Color',bg);
            previewGrid=uigridlayout(preview,[1 1],'Padding',[12 12 12 12],'BackgroundColor',bg);
            uitextarea(previewGrid,'Value',previewLines,'Editable','off','FontName','Consolas','FontSize',12);
        catch err
            uialert(fig,err.message,'No se pudo generar la vista previa');
        end
    end

    function setLevels(levels)
        parts=arrayfun(@(v) sprintf('%d %%',v),levels,'UniformOutput',false);
        parts{1}=['abierta ' parts{1}]; parts{end}=['cerrada ' parts{end}];
        if numel(levels)==2
            detail='La mano avanza mientras dure la contraccion y se detiene al relajar.';
        else
            detail='Cada gesto lleva la mano al siguiente nivel en la direccion de la intencion.';
        end
        prompt.Value={['Niveles de la mano: ' strjoin(parts,', ') '.'],detail};
        serverStatus.Text=sprintf('Niveles actualizados: %s. Se aplican al iniciar el agente.',...
            strjoin(arrayfun(@num2str,levels,'UniformOutput',false),' / '));
        refreshPromptPreview();
    end

% ======================================================= USB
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

% ======================================================= LLM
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
                    message=sprintf('LLM %s: %.0f ms HTTP | %.0f ms total | %.0f tokens entrada / %.0f salida | %d bytes.',...
                        report.model,metrics.http_ms,metrics.total_ms,metrics.prompt_tokens,...
                        metrics.completion_tokens,metrics.payload_bytes);
                    message=[message sprintf(' Primera: %.0f ms; preparacion: %d consultas.',...
                        report.first_ms,numel(report.samples))];
                    if metrics.total_ms>1000*llmDecisionTimeout.Value
                        message=[message ' Supera el plazo de decision; no es apto con este ajuste.'];
                    end
                else
                    message=['Prueba LLM sin herramienta valida: ' report.reason];
                end
                finishLlmProbe(message);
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

    function onTestLlm(~,~)
        queueModels();
    end

    function onPrepareLms(~,~)
        if running, serverStatus.Text='Detenga el agente antes de recargar el modelo.'; return; end
        if ~strcmp(provider.Value,'lmstudio')
            serverStatus.Text='Optimizar solo esta disponible con LM Studio.'; return
        end
        prepareLmsButton.Enable='off'; startButton.Enable='off';
        serverStatus.Text=['Configurando LM Studio para ' llmModel.Value ...
            ' (puede tardar mientras carga el modelo)...'];
        paintIndicator(indicatorLlm,'LLM','Cargando modelo',false);
        drawnow;
        try
            report=agent_lmstudio_prepare(readUiConfig());
            queueModels();
            serverStatus.Text=[report.message ' Pulse Medir / preparar LLM para ver la latencia.'];
            serverStatus.Tooltip=serverStatus.Text;
        catch err
            serverStatus.Text=['No se pudo configurar LM Studio: ' err.message];
            serverStatus.Tooltip=serverStatus.Text;
            paintIndicator(indicatorLlm,'LLM','Error al cargar',false);
        end
        if isvalid(fig), prepareLmsButton.Enable='on'; startButton.Enable='on'; end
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
        placeholders={'Escribe o actualiza modelos','Sin modelos disponibles','Sin conexion'};
        if ~any(strcmp(modelList.Value,placeholders))
            llmModel.Value=modelList.Value;
        end
    end

    function queueModels()
        paintIndicator(indicatorLlm,'LLM','Comprobando',false);
        serverStatus.Text='Consultando modelos disponibles...';
        drawnow limitrate nocallbacks;
        try
            [ids,info]=agent_list_llm_models(llmUrl.Value);
            if isempty(ids)
                setModelItems({'Sin modelos disponibles'});
                paintIndicator(indicatorLlm,'LLM','Sin modelos',false);
                serverStatus.Text='Servidor accesible, sin modelos de chat.';
                return
            end
            labels=cell(1,numel(info));
            for modelIndex=1:numel(info)
                tags={};
                if isequal(info(modelIndex).loaded,true), tags{end+1}='cargado'; %#ok<AGROW>
                elseif isequal(info(modelIndex).loaded,false), tags{end+1}='no cargado'; end %#ok<AGROW>
                if info(modelIndex).reasoning, tags{end+1}='razonamiento: lento'; end %#ok<AGROW>
                if info(modelIndex).size_b>8, tags{end+1}=sprintf('%gB: lento',info(modelIndex).size_b); end %#ok<AGROW>
                labels{modelIndex}=info(modelIndex).id;
                if ~isempty(tags), labels{modelIndex}=sprintf('%s  (%s)',info(modelIndex).id,strjoin(tags,', ')); end
            end
            modelList.Items=labels; modelList.ItemsData=cellstr(ids);
            % Se respeta el modelo escrito si esta cargado; si no, el primero
            % de la lista ordenada (cargado, sin razonamiento, <=8B).
            current=find(ids==string(llmModel.Value),1);
            chosen=1;
            if ~isempty(current) && ~info(current).reasoning && ~(info(current).size_b>8)
                chosen=current; % se respeta el modelo escrito si es apto
            end
            modelList.Value=char(ids(chosen)); llmModel.Value=char(ids(chosen));
            selected=info(chosen);
            if isequal(selected.loaded,false)
                paintIndicator(indicatorLlm,'LLM','Modelo sin cargar',false);
                serverStatus.Text=sprintf(['%s no esta cargado. Pulse Optimizar LM Studio para cargarlo ' ...
                    'con parametros rapidos (tambien se hace solo al iniciar el agente).'],selected.id);
            elseif selected.reasoning || selected.size_b>8
                paintIndicator(indicatorLlm,'LLM','Modelo lento',false);
                serverStatus.Text=sprintf(['%s es grande o de razonamiento y no responde en el plazo ' ...
                    'de control. Cargue un modelo pequeno (<=8B) sin razonamiento.'],selected.id);
            else
                paintIndicator(indicatorLlm,'LLM','Conectado',true);
                serverStatus.Text=sprintf('%d modelo(s) en %s. Seleccionado: %s.',...
                    numel(ids),provider.Value,selected.id);
            end
        catch err
            setModelItems({'Sin conexion'});
            paintIndicator(indicatorLlm,'LLM','Sin conexion',false);
            serverStatus.Text=['No se pudieron cargar modelos: ' err.message];
        end
    end

    function setModelItems(items)
        modelList.Items=items; modelList.ItemsData=items; modelList.Value=items{1};
    end

% ======================================================= Otros controles
    function onStop(~,~)
        if ~running || stopRequested, return; end
        stopRequested=true;
        status.Text='Deteniendo y guardando registro...';
        finishRun(true,[]);
    end

    function onSourceChanged(~,~)
        if strcmp(source.Value,'myo_mex')
            cycles.Value=100000; % se controla con Detener
        else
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
            note=['LLM con herramientas: elige apertura, cierre o flexion(grado) al empezar ' ...
                'cada gesto, con la posicion medida de la mano; MATLAB valida limites.'];
        else
            note='Reglas: cierra o abre hacia el extremo mientras dure el gesto.';
        end
        if strcmp(source.Value,'myo_mex')
            note=[note ' MyoMex en vivo: abre Myo Connect y conecta el brazalete.'];
        else
            note=[note ' CSV: no requiere Myo Connect.'];
        end
        modeNote.Text=note;
    end

    function onSafetyChanged(~,~)
        limitLine.Value=maxClosure.Value;
        centerSimulator.Text=sprintf('Simulador al %.0f %%',min(50,maxClosure.Value));
        centerSimulator.ButtonPushedFcn=@(~,~) prepareSimulator(min(50,maxClosure.Value));
        safetyNote.Text=sprintf('Cierre permitido: 0-%.0f %% del recorrido de cada actuador',...
            maxClosure.Value);
        refreshPromptPreview();
    end

    function onEndpointChanged(~,~)
        paintIndicator(indicatorSim,'Simulador','Sin comprobar',false);
        paintIndicator(indicatorHardware,'Protesis','Sin comprobar',false);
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
            myoValidationText=['Validado ' char(stamp)];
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
        label.Text=sprintf('●  %s: %s',name,detail);
        if connected
            label.FontColor=green; label.BackgroundColor=[0.89 0.96 0.90];
        else
            label.FontColor=[0.62 0.33 0.12]; label.BackgroundColor=[0.99 0.94 0.88];
        end
    end

    function onTestSim(~,~)
        try
            simState=webread([simUrl.Value '/api/state'],weboptions('Timeout',3));
            serverStatus.Text=['Simulador conectado. Perfil: ' char(simState.profile)];
            paintIndicator(indicatorSim,'Simulador','OK',true);
        catch err
            serverStatus.Text=['Simulador no responde: ' err.message];
            paintIndicator(indicatorSim,'Simulador','Sin conexion',false);
        end
        if strcmp(hardwareMode.Value,'serial')
            paintIndicator(indicatorHardware,'Protesis','USB: usar Leer USB',false);
        elseif isempty(strtrim(hardwareUrl.Value))
            paintIndicator(indicatorHardware,'Protesis','Sin configurar',false);
        else
            ok=agent_probe_endpoint(hardwareUrl.Value,'hardware');
            if ok, paintIndicator(indicatorHardware,'Protesis','OK',true);
            else, paintIndicator(indicatorHardware,'Protesis','Sin conexion',false); end
        end
    end

    function onPickCsv(~,~)
        [name,folder]=uigetfile('*.csv','Elegir ensayo CSV',fileparts(csvField.Value));
        if isequal(name,0), return; end
        csvField.Value=fullfile(folder,name);
        source.Value='csv';
        trials=load_replay_trials(csvField.Value,c0.window_samples);
        cycles.Value=sum([trials.windows]);
        onPlannerChanged([],[]);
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
            onPlannerChanged([],[]);
            status.Text=sprintf('Sesion seleccionada: %d ensayos, %d ventanas',...
                numel(trials),cycles.Value);
        catch err
            uialert(fig,err.message,'Sesion no valida');
        end
    end

    function onLoadLog(~,~)
        files=dir(fullfile(base,'logs','integrated_*.csv'));
        if isempty(files), status.Text='Aun no hay registros integrados.'; return; end
        [~,newest]=max([files.datenum]);
        loadLogFile(fullfile(files(newest).folder,files(newest).name));
    end

    function onLoadAnyLog(~,~)
        [name,folder]=uigetfile('*.csv','Elegir registro del agente',fullfile(base,'logs'));
        if isequal(name,0), return; end
        loadLogFile(fullfile(folder,name));
    end

    function loadLogFile(logFile)
        if running, status.Text='Detenga el agente antes de cargar un registro.'; return; end
        try
            logTable=readtable(logFile,'TextType','string');
            records=recordsFromTable(logTable);
            events=eventsFromRecords(records);
            logPath.Text=['Registro cargado: ' logFile];
            verdict=readVerdict(logFile);
            if ~isempty(verdict), logPath.Text=[verdict '  ·  ' logFile]; end
            renderHistory(); renderPerformance();
            renderTimeline(liveClosureLine,liveTargetLine,liveIntentLine,timelineAxes,80);
            status.Text=sprintf('Registro cargado: %d ciclos.',numel(records.cycle));
        catch err
            uialert(fig,err.message,'No se pudo cargar el registro');
        end
    end

    function r=recordsFromTable(t)
        r=emptyRecords(); targetValue=NaN;
        names=t.Properties.VariableNames;
        limits=configLimits();
        for row=1:height(t)
            args=struct();
            if ismember('arguments_json',names), args=safeJson(t.arguments_json(row)); end
            toolName=char(t.tool(row));
            targetValue=targetFromCall(toolName,args,targetValue);
            closure=NaN;
            if ismember('positions_after_json',names)
                positions=safeJson(t.positions_after_json(row));
                if isstruct(positions) && isfield(positions,'A')
                    closure=mean(closureVector(positions,limits));
                end
            end
            stages=nan(1,7);
            for fieldIndex=1:7
                stages(fieldIndex)=tableValue(t,stageFields{fieldIndex},row,NaN);
            end
            reasonText=string(t.reason(row));
            rec=struct('cycle',t.cycle(row),'prediction',t.prediction(row),...
                'expected',tableValue(t,'expected_direction',row,NaN),...
                'confidence',t.confidence(row),...
                'applied',tableValue(t,'applied_direction',row,0),...
                'tool',string(toolName),'reason',reasonText,...
                'call',string(describeCall(toolName,args)),'closure',closure,...
                'target',targetValue,'latched',startsWith(reasonText,"Objetivo del gesto"),...
                'llm_ms',max(0,tableValue(t,'llm_ms',row,0)),'cycle_ms',t.cycle_ms(row),...
                'model_load_ms',tableValue(t,'model_load_ms',row,0),'stages',stages);
            r=appendRecord(r,rec);
        end
    end

    function list=eventsFromRecords(r)
        list={}; previous='';
        for row=1:numel(r.cycle)
            key=sprintf('%s|%d|%s',r.tool(row),r.applied(row),...
                regexprep(char(r.reason(row)),'[\d\.]+','#'));
            if r.latched(row), key=sprintf('%s|%d|latched',r.tool(row),r.applied(row)); end
            if strcmp(key,previous), continue; end
            previous=key;
            llmText='';
            if r.llm_ms(row)>0, llmText=sprintf(' · LLM %.0f ms',r.llm_ms(row)); end
            list=[{sprintf('c%04d  %-6s → %-20s%s · %s',r.cycle(row),...
                intentShort{r.prediction(row)+2},char(r.call(row)),llmText,char(r.reason(row)))};list]; %#ok<AGROW>
        end
    end

    function verdict=readVerdict(csvFile)
        % Veredicto del resumen que la sesion escribe junto al CSV.
        verdict='';
        summaryFile=regexprep(char(csvFile),'\.csv$','_resumen.json');
        if ~isfile(summaryFile), return; end
        try
            summary=jsondecode(fileread(summaryFile));
            verdict=char(summary.veredicto);
        catch
        end
    end

    function limits=configLimits()
        limits=struct();
        for key='ABCDEF'
            bound=c0.hardware_limits.(key);
            limits.(key)=struct('min',bound(1),'max',bound(2));
        end
    end

    function onOpenSimulator(~,~)
        web([simUrl.Value '/'],'-browser');
    end

    function prepareSimulator(percent)
        % Coloca el simulador en un porcentaje de cierre, sin superar el tope.
        if running
            status.Text='Deten el agente antes de preparar el simulador.';
            return
        end
        percent=min(percent,maxClosure.Value);
        try
            c=readUiConfig(); c.target='simulator';
            simState=agent_read_state(c);
            letters='ABCDEF'; tokens=cell(1,6);
            for actuatorIndex=1:6
                key=letters(actuatorIndex); lim=simState.limits.(key);
                initialFraction=percent/100;
                midpoint=floor(double(lim.min)+initialFraction*...
                    double(lim.max-lim.min));
                tokens{actuatorIndex}=sprintf('%c%d',key,midpoint);
            end
            agent_send_frame(strjoin(tokens,','),c);
            status.Text=sprintf('Simulador preparado al %.0f %%. Ya puedes iniciar.',percent);
            poseLabel.Text=sprintf('Posicion inicial: %.0f %% cerrada',percent);
        catch err
            status.Text=['No se pudo preparar el simulador: ' err.message];
        end
    end

    function onOpenLogs(~,~)
        folder=fullfile(base,'logs');
        if ~isfolder(folder), mkdir(folder); end
        winopen(folder);
    end

    function onTabChanged(~,~)
        updateMyoIndicator();
        if tabs.SelectedTab==signalTab && ~isempty(signalBuffer), renderSignals(); end
        if tabs.SelectedTab==historyTab, renderHistory(); end
        if tabs.SelectedTab==performanceTab, renderPerformance(); end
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

% ======================================================= Componentes
    function label=pill(parent,row,col,textValue)
        label=uilabel(parent,'Text',['●  ' textValue],'FontSize',11,...
            'FontColor',muted,'BackgroundColor',[0.93 0.94 0.96],...
            'HorizontalAlignment','center');
        place(label,row,col);
    end

    function section(parent,row,textValue)
        label=uilabel(parent,'Text',textValue,'FontSize',11,'FontWeight','bold',...
            'FontColor',[0.65 0.31 0.02]);
        place(label,row,[1 2]);
    end

    function fieldLabel(parent,row,textValue)
        label=uilabel(parent,'Text',textValue,'FontColor',ink);
        place(label,row,1);
    end

    function label=caption(parent,row,textValue)
        label=uilabel(parent,'Text',textValue,'FontSize',10,'FontWeight','bold',...
            'FontColor',muted); label.Layout.Row=row;
    end

    function [value,captionLabel]=kpi(parent,col,captionText)
        box=uigridlayout(parent,[2 1],'RowHeight',{18,'1x'},'Padding',[12 6 12 6],...
            'RowSpacing',0,'BackgroundColor',card);
        box.Layout.Column=col;
        captionLabel=uilabel(box,'Text',upper(captionText),'FontSize',10,'FontWeight','bold',...
            'FontColor',muted); captionLabel.Layout.Row=1;
        value=uilabel(box,'Text','—','FontSize',22,'FontWeight','bold','FontColor',navy);
        value.Layout.Row=2;
    end

    function value=miniStat(parent,row,col,captionText)
        box=uigridlayout(parent,[2 1],'RowHeight',{16,'1x'},'Padding',[8 2 8 2],...
            'RowSpacing',0,'BackgroundColor',[0.96 0.97 0.98]);
        place(box,row,col);
        statCaption=uilabel(box,'Text',captionText,'FontSize',10,'FontColor',muted);
        statCaption.Layout.Row=1;
        value=uilabel(box,'Text','—','FontSize',18,'FontWeight','bold','FontColor',navy);
        value.Layout.Row=2;
    end

    function gridHandle=cardGrid(parent,row,titleText,dims,rowHeights,columnWidths)
        panel=uipanel(parent,'Title',titleText,'FontWeight','bold',...
            'ForegroundColor',navy,'BackgroundColor',card,'BorderType','none');
        panel.Layout.Row=row;
        gridHandle=uigridlayout(panel,dims,'RowHeight',rowHeights,'ColumnWidth',columnWidths,...
            'Padding',[12 8 12 10],'RowSpacing',6,'ColumnSpacing',8,'BackgroundColor',card);
    end

    function axesHandle=panelAxes(parent,cellPosition,titleText)
        % Panel blanco con titulo y unos ejes limpios dentro.
        panel=uipanel(parent,'Title',titleText,'FontWeight','bold',...
            'ForegroundColor',navy,'BackgroundColor',card,'BorderType','none');
        if isscalar(cellPosition), panel.Layout.Column=cellPosition;
        else, panel.Layout.Row=cellPosition(1); panel.Layout.Column=cellPosition(2); end
        inner=uigridlayout(panel,[1 1],'Padding',[6 6 6 6],'BackgroundColor',card);
        axesHandle=uiaxes(inner);
        axesHandle.Toolbar.Visible='off';
        disableDefaultInteractivity(axesHandle);
        axesHandle.Color=card; axesHandle.FontSize=11;
        axesHandle.XColor=muted; axesHandle.YColor=muted;
        axesHandle.GridAlpha=0.12; axesHandle.Box='off';
        axesHandle.TickLabelInterpreter='none'; % mantener_posicion sin subindices
    end

    function [closureLine,targetStairs,intentStairs]=timelinePlot(axesHandle)
        yyaxis(axesHandle,'left');
        closureLine=plot(axesHandle,nan,nan,'-','Color',navy,'LineWidth',2.2,...
            'DisplayName','Cierre medio (%)');
        hold(axesHandle,'on');
        targetStairs=stairs(axesHandle,nan,nan,'--','Color',orange,'LineWidth',1.8,...
            'DisplayName','Objetivo (%)');
        hold(axesHandle,'off');
        axesHandle.YLim=[-5 105]; ylabel(axesHandle,'Cierre (%)'); axesHandle.YColor=navy;
        yyaxis(axesHandle,'right');
        intentStairs=stairs(axesHandle,nan,nan,'-','Color',[0.55 0.58 0.62],...
            'LineWidth',1.2,'DisplayName','Intencion autorizada');
        axesHandle.YLim=[-1.4 1.4]; axesHandle.YTick=[-1 0 1];
        axesHandle.YTickLabel={'Abrir','Reposo','Cerrar'}; axesHandle.YColor=muted;
        xlabel(axesHandle,'Ciclo'); grid(axesHandle,'on');
        legend(axesHandle,[closureLine targetStairs intentStairs],'Location','northwest',...
            'Orientation','horizontal');
    end

    function [textValue,color]=decisionSource(reason,latched,llmMs)
        reason=char(reason);
        if latched || startsWith(reason,'Objetivo del gesto')
            textValue='Objetivo del gesto (sin nueva consulta)'; color=[0.36 0.55 0.80];
        elseif startsWith(reason,'LLM') && llmMs>0
            textValue=sprintf('Decidido por el LLM · %.0f ms',llmMs); color=orange;
        elseif startsWith(reason,'LLM')
            textValue='Respuesta del LLM descartada'; color=red;
        elseif contains(reason,'planificador validado')
            textValue='Reglas (planificador validado)'; color=navy;
        else
            textValue='Seguridad local / sin movimiento'; color=muted;
        end
    end
end

% ======================================================= Funciones locales
function place(component,row,column)
component.Layout.Row=row; component.Layout.Column=column;
end

function values=closureVector(positions,limits)
letters='ABCDEF'; values=zeros(1,6);
for j=1:6
    key=letters(j); lim=limits.(key);
    values(j)=100*(double(positions.(key))-double(lim.min))/max(1,double(lim.max-lim.min));
end
values=max(0,min(100,values));
end

function targetValue=targetFromCall(tool,args,previous)
% Nivel objetivo (%) implicado por la herramienta; las retenciones lo conservan.
targetValue=previous;
tool=char(tool);
if strcmp(tool,'set_flexion') && isstruct(args) && isfield(args,'grado')
    targetValue=double(args.grado);
elseif strcmp(tool,'move_hand') && isstruct(args) && isfield(args,'direction')
    if double(args.direction)>0, targetValue=100; else, targetValue=0; end
end
end

function textValue=describeCall(tool,args)
tool=char(tool);
switch tool
    case 'set_flexion'
        grado=NaN; if isstruct(args) && isfield(args,'grado'), grado=double(args.grado); end
        textValue=sprintf('flexion(grado=%g)',grado);
    case 'move_hand'
        direction=0; if isstruct(args) && isfield(args,'direction'), direction=double(args.direction); end
        if direction>0, textValue='cierre()'; else, textValue='apertura()'; end
    case 'hold_position'
        textValue='mantener_posicion()';
    otherwise
        textValue=[tool '()'];
end
end

function moving=isMove(tools)
moving=tools=="move_hand" | tools=="set_flexion";
end

function value=safeJson(textValue)
value=struct();
try
    textValue=char(textValue);
    if ~isempty(textValue), value=jsondecode(textValue); end
catch
end
end

function value=tableValue(t,name,row,default)
value=default;
if ismember(name,t.Properties.VariableNames)
    value=double(t.(name)(row));
    if isnan(value), value=default; end
end
end

function values=percentile(data,p)
% Percentil por columnas sin Statistics Toolbox (interpolacion lineal).
if isvector(data), data=data(:); end
values=nan(1,size(data,2));
for k=1:size(data,2)
    column=sort(data(isfinite(data(:,k)),k));
    if isempty(column), continue; end
    position=1+(numel(column)-1)*p/100;
    low=floor(position); high=ceil(position);
    values(k)=column(low)+(position-low)*(column(high)-column(low));
end
end
