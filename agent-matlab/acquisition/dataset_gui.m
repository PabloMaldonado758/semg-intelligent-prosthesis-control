function [fig,cleanup,isConnected] = dataset_gui(parent)
% GUI manual: preparar -> iniciar -> revisar -> guardar o repetir.
old=findall(groot,'Type','figure','Name','Captura manual sEMG Myo');
for k=1:numel(old)
    close(old(k));
end
embedded=nargin>0 && ~isempty(parent);
if embedded
    fig=ancestor(parent,'figure');
    host=parent;
else
    fig=uifigure('Name','Captura manual sEMG Myo','Position',[60 40 1400 930],...
        'CloseRequestFcn',@closeFigure);
    host=fig;
end
cleanup=@releaseCapture;
isConnected=@myoReady;
navy=[0 42 92]/255; red=[238 46 36]/255;
yellow=[253 190 87]/255;
if embedded
    host.BackgroundColor=[0.95 0.96 0.98];
else
    fig.Color=[0.95 0.96 0.98];
end
mm=[]; m=[]; uiTimer=[]; recording=false; countingDown=false;
preview=false; closing=false; countdownStart=[]; lastCount=4;
c=[]; protocol=[]; trialIndex=1; root=''; startTic=[];
onsetSample=NaN; switchSample=NaN; wallStart=[]; wallEnd=[]; trialEmg=[]; trialTime=[];
manifest=[];
header=uipanel(host,'Position',[0 820 1400 110],'BorderType','none',...
    'BackgroundColor',[1 1 1]);
logoPath=fullfile(fileparts(fileparts(mfilename('fullpath'))),'assets',...
    'logo-epn-alan-turing.png');
if isfile(logoPath)
    uiimage(header,'ImageSource',logoPath,'ScaleMethod','fit',...
        'Position',[22 9 315 88],...
        'AltText','Escuela Politecnica Nacional y Laboratorio Alan Turing');
end
uilabel(header,'Text','Captura sEMG para estudio de intencion',...
    'FontSize',21,'FontWeight','bold','FontColor',navy,...
    'Position',[355 51 980 38]);
uilabel(header,'Text','MyoMex  |  8 canales  |  apertura, reposo y cierre  |  una sesion por conjunto',...
    'FontSize',12,'FontColor',[0.65 0.31 0.02],...
    'Position',[355 25 980 24]);
uilabel(host,'Text','Plan de sesion y preparacion','FontSize',19,'FontWeight','bold',...
    'FontColor',navy,'Position',[25 785 650 30]);
uilabel(host,'Text','Elige participante y conjunto antes de conectar. Cada ensayo empieza manualmente y solo se guarda tras revisarlo.',...
    'Position',[25 758 1345 24]);
uilabel(host,'Text','Participante','Position',[25 722 100 25]);
subject=uieditfield(host,'text','Value','P001','Position',[130 722 140 27]);
uilabel(host,'Text','Brazo','Position',[300 722 55 25]);
arm=uidropdown(host,'Items',{'right','left'},'Position',[355 722 110 27]);
uilabel(host,'Text','Conjunto','Position',[490 722 75 25]);
split=uidropdown(host,'Items',{'Entrenamiento','Validacion','Prueba final'},...
    'ItemsData',{'train','validation','test'},'Value','train',...
    'Position',[570 722 170 27]);
uilabel(host,'Text','Repeticiones','Position',[760 722 100 25]);
reps=uieditfield(host,'numeric','Value',5,'Limits',[1 20],...
    'RoundFractionalValues','on','Position',[855 722 65 27]);
connectButton=uibutton(host,'push','Text','Conectar Myo','Position',[940 719 170 34],...
    'BackgroundColor',navy,'FontColor',[1 1 1],...
    'ButtonPushedFcn',@connectMyo);
disconnectButton=uibutton(host,'push','Text','Desconectar Myo',...
    'Position',[1125 719 190 34],'Enable','off',...
    'BackgroundColor',red,'FontColor',[1 1 1],...
    'ButtonPushedFcn',@disconnectMyo);
instruction=uilabel(host,'Text','1. Conecta el brazalete en Myo Connect.  2. Pulsa Conectar Myo.',...
    'FontSize',18,'FontWeight','bold','WordWrap','on',...
    'Position',[25 632 1345 70]);
phaseLabel=uilabel(host,'Text','Sin conexion. Todavia no se esta grabando.','FontSize',14,...
    'Position',[25 598 1345 28]);
timelineLabel=uilabel(host,'Text','Primero: calibracion de reposo (5 s).',...
    'FontSize',13,'Position',[25 575 1345 20]);
uipanel(host,'Position',[25 540 1345 30],'BorderType','none',...
    'BackgroundColor',[0.9 0.9 0.9]);
progressFill=uipanel(host,'Position',[25 540 1 30],'BorderType','none',...
    'BackgroundColor',[0.35 0.65 0.95]);
timeLabel=uilabel(host,'Text','0.0 / 5.0 s','FontSize',14,'FontWeight','bold',...
    'HorizontalAlignment','center','Position',[610 540 180 30]);
startButton=uibutton(host,'push','Text','Iniciar ensayo','Position',[25 502 180 42],...
    'BackgroundColor',navy,'FontColor',[1 1 1],...
    'Enable','off','ButtonPushedFcn',@startTrial);
stopButton=uibutton(host,'push','Text','Detener y descartar','Position',[220 502 180 42],...
    'BackgroundColor',red,'FontColor',[1 1 1],...
    'Enable','off','ButtonPushedFcn',@stopTrial);
repeatButton=uibutton(host,'push','Text','Repetir ensayo','Position',[415 502 180 42],...
    'BackgroundColor',yellow,'FontColor',navy,...
    'Enable','off','ButtonPushedFcn',@repeatTrial);
saveButton=uibutton(host,'push','Text','Guardar y seguir','Position',[610 502 180 42],...
    'BackgroundColor',navy,'FontColor',[1 1 1],...
    'Enable','off','ButtonPushedFcn',@saveTrial);
palette=lines(8); traces=gobjects(1,8); channelAxes=gobjects(1,8);
for channel=1:8
    col=mod(channel-1,4); row=floor((channel-1)/4);
    xPos=25+255*col; yPos=280-220*row;
    channelAxes(channel)=uiaxes(host,'Position',[xPos yPos 245 210]);
    ax=channelAxes(channel);
    title(ax,sprintf('Canal CH%d',channel-1),'FontSize',11);
    xlabel(ax,'Tiempo (s)'); ylabel(ax,'sEMG normalizada');
    traces(channel)=plot(ax,nan,nan,'Color',palette(channel,:),'LineWidth',1);
    xlim(ax,[0 1]); ylim(ax,[-1 1]); yticks(ax,[-1 0 1]); grid(ax,'on');
end
uilabel(host,'Text','Tomas guardadas','FontWeight','bold','Position',[1060 465 300 25]);
planStatus=uilabel(host,'Text','Plan: 1 reposo + 20 ensayos | 0 guardados',...
    'FontColor',navy,'FontWeight','bold','WordWrap','on',...
    'Position',[1060 494 300 34]);
savedTable=uitable(host,'Position',[1060 80 300 380],...
    'ColumnName',{'#','Accion','Muestras','Calidad'},...
    'ColumnWidth',{35,120,65,65},'Data',cell(0,4));
pathLabel=uilabel(host,'Text','Salida: pendiente','Position',[25 15 1345 30]);

    function connectMyo(~,~)
        if myoReady(), return; end
        if ~isempty(uiTimer) && isvalid(uiTimer)
            stop(uiTimer); delete(uiTimer); uiTimer=[];
        end
        c=dataset_config(); c.subject_id=strtrim(subject.Value);
        c.arm=arm.Value; c.repetitions=reps.Value;
        c.dataset_split=split.Value;
        c.session_id=[c.dataset_split '_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))];
        try
            assert(~isempty(regexp(c.subject_id,'^[A-Za-z0-9_-]+$','once')),...
                'Use solo letras, numeros, guion o guion bajo en participante.');
            setup_myo_mex(c);
            instruction.Text='Conectando con Myo Connect...';
            phaseLabel.Text='Espera a que aparezca la primera consigna.'; drawnow;
            mm=connect_myo_mex(); m=mm.myoData(1);
            mm.deleteFcn=@onMyoDeleted;
            m.stopStreaming(); m.clearLogs();
            protocol=build_capture_protocol(c);
            manifest=[];
            trialIndex=1; savedTable.Data=cell(0,4);
            root=fullfile(c.output_root,c.subject_id,c.session_id);
            if ~isfolder(root), mkdir(root); end
            sessionInfo=struct('subject_id',c.subject_id,'session_id',c.session_id,...
                'dataset_split',c.dataset_split,'arm',c.arm,...
                'repetitions',c.repetitions,'planned_trials',height(protocol),...
                'sample_rate_hz',200,'label_source','human_instruction',...
                'encoder_available',false);
            writelines(jsonencode(sessionInfo),fullfile(root,'session_info.json'));
            pathLabel.Text=['Salida: ' root];
            uiTimer=timer('ExecutionMode','fixedSpacing','Period',0.1,...
                'TimerFcn',@tick);
            connectButton.Enable='off'; subject.Editable='off';
            disconnectButton.Enable='on';
            arm.Enable='off'; split.Enable='off'; reps.Editable='off';
            planStatus.Text=sprintf('%s | %s | 0 de %d tomas guardadas',...
                c.subject_id,c.dataset_split,height(protocol));
            showTrial();
        catch err
            if ~isempty(mm) && isvalid(mm)
                try
                    delete(mm);
                catch
                end
            end
            mm=[]; m=[];
            connectButton.Enable='on';
            disconnectButton.Enable='off';
            instruction.Text='No se pudo conectar. Revisa Myo Connect y pulsa Conectar Myo.';
            phaseLabel.Text=['Detalle: ' err.message];
            uialert(fig,err.message,'Conexion Myo');
        end
    end

    function disconnectMyo(~,~)
        if preview
            instruction.Text='Antes de desconectar, guarda o repite la toma pendiente.';
            return
        end
        if recording || countingDown, stopTrial([],[]); end
        if ~isempty(uiTimer) && isvalid(uiTimer)
            stop(uiTimer); delete(uiTimer); uiTimer=[];
        end
        if ~isempty(mm) && isvalid(mm), delete(mm); end
        mm=[]; m=[];
        startButton.Enable='off'; stopButton.Enable='off';
        repeatButton.Enable='off'; saveButton.Enable='off';
        connectButton.Enable='on'; disconnectButton.Enable='off';
        subject.Editable='on'; arm.Enable='on'; split.Enable='on'; reps.Editable='on';
        instruction.Text='Myo desconectado. Puedes conectarlo para una sesion nueva.';
        phaseLabel.Text='Las tomas guardadas permanecen en disco.';
        timelineLabel.Text='Sin conexion. No se esta grabando.';
    end

    function showTrial()
        if trialIndex>height(protocol)
            instruction.Text='Sesion completa. Todas las tomas aprobadas estan guardadas.';
            phaseLabel.Text='Puedes cerrar esta ventana.';
            timelineLabel.Text='Captura finalizada.';
            startButton.Enable='off'; repeatButton.Enable='off';
            saveButton.Enable='off'; return;
        end
        planStatus.Text=sprintf('%s | %s | %d de %d tomas guardadas',...
            c.subject_id,c.dataset_split,trialIndex-1,height(protocol));
        pattern=char(protocol.pattern(trialIndex));
        instruction.Text=cue(pattern,false);
        if strcmp(pattern,'relax')
            phaseLabel.Text=sprintf('Ensayo %d de %d | Calibracion inicial | Pulsa Iniciar ensayo.',...
                trialIndex,height(protocol));
        else
            phaseLabel.Text=sprintf('Ensayo %d de %d | Repeticion %d | Pulsa Iniciar ensayo cuando estes listo.',...
                trialIndex,height(protocol),protocol.repetition(trialIndex));
        end
        if strcmp(pattern,'relax')
            timelineLabel.Text='Azul: reposo durante 5 s. La cuenta regresiva ocurre antes de grabar.';
        elseif contains(pattern,'then')
            timelineLabel.Text='Azul: reposo 2 s  |  Verde: primer gesto 1.5 s  |  Naranja: segundo gesto 1.5 s.';
        else
            timelineLabel.Text='Azul: reposo 2 s  |  Verde: gesto 2 s.';
        end
        setProgress(0,protocol.duration_s(trialIndex),[0.35 0.65 0.95]);
        startButton.Enable='on'; stopButton.Enable='off';
        repeatButton.Enable='off'; saveButton.Enable='off';
        for traceIndex=1:8
            set(traces(traceIndex),'XData',nan,'YData',nan);
        end
    end

    function startTrial(~,~)
        if recording || countingDown || trialIndex>height(protocol), return; end
        if ~myoReady(), myoLost(); return; end
        preview=false; trialEmg=[]; trialTime=[]; onsetSample=NaN; switchSample=NaN;
        countingDown=true; countdownStart=tic; lastCount=4;
        startButton.Enable='off'; stopButton.Enable='on';
        repeatButton.Enable='off'; saveButton.Enable='off';
        instruction.Text='PREPARATE: la grabacion comenzara al terminar la cuenta regresiva.';
        setProgress(0,protocol.duration_s(trialIndex),[0.35 0.65 0.95]);
        try
            start(uiTimer);
            countdownTick();
        catch err
            countingDown=false;
            if ~isempty(uiTimer) && isvalid(uiTimer), stop(uiTimer); end
            stopButton.Enable='off'; startButton.Enable='on';
            phaseLabel.Text=['No se pudo iniciar la cuenta: ' err.message];
        end
    end

    function countdownTick()
        remaining=3-toc(countdownStart);
        count=max(1,ceil(remaining));
        if remaining>0
            if count~=lastCount
                lastCount=count;
                playCue(650);
            end
            instruction.Text=sprintf('GRABACION EN %d... Mano suelta, lista para la toma.',count);
            phaseLabel.Text='Cuenta regresiva: todavia no se esta grabando.';
            timeLabel.Text=sprintf('Inicia en %d s',count);
        else
            countingDown=false;
            beginRecording();
        end
    end

    function beginRecording()
        if ~myoReady(), myoLost(); return; end
        try
            m.clearLogs(); m.startStreaming();
            wallStart=datetime('now','TimeZone','UTC'); startTic=tic;
            recording=true;
            if protocol.kind(trialIndex)=="relax"
                instruction.Text=cue('relax',true);
            else
                instruction.Text='REPOSO: deja la mano en posicion comoda y suelta durante 2 s.';
            end
            playCue(1050);
        catch err
            if ~myoReady(), myoLost();
            else
                recording=false;
                if isvalid(uiTimer), stop(uiTimer); end
                phaseLabel.Text=['No se pudo iniciar: ' err.message];
                startButton.Enable='on'; stopButton.Enable='off';
            end
        end
    end

    function tick(~,~)
        if ~isvalid(fig), return; end
        if countingDown, countdownTick(); return; end
        if ~recording, return; end
        if ~myoReady(), myoLost(); return; end
        try
        elapsed=toc(startTic);
        p=protocol(trialIndex,:); pattern=char(p.pattern);
        duration=p.duration_s; n=size(m.emg_log,1);
        if ~strcmp(pattern,'relax') && isnan(onsetSample) && elapsed>=c.pre_relax_s
            onsetSample=n;
            instruction.Text=cue(pattern,true);
            playCue(1050);
        end
        if contains(pattern,'then') && ~isnan(onsetSample) && ...
                isnan(switchSample) && elapsed>=c.pre_relax_s+c.reversal_duration_s/2
            switchSample=n;
            instruction.Text=cue(pattern,true,true);
            playCue(1350);
        end
        if strcmp(pattern,'relax')
            stage='REPOSO'; stageRemaining=duration-elapsed;
            barColor=[0.35 0.65 0.95];
        elseif isnan(onsetSample)
            stage='REPOSO'; stageRemaining=c.pre_relax_s-elapsed;
            barColor=[0.35 0.65 0.95];
        elseif contains(pattern,'then') && isnan(switchSample)
            stage='PRIMER GESTO'; barColor=[0.35 0.75 0.45];
            stageRemaining=c.pre_relax_s+c.reversal_duration_s/2-elapsed;
        elseif contains(pattern,'then')
            stage='SEGUNDO GESTO'; stageRemaining=duration-elapsed;
            barColor=[0.96 0.62 0.28];
        else
            stage='GESTO'; stageRemaining=duration-elapsed;
            barColor=[0.35 0.75 0.45];
        end
        setProgress(min(elapsed,duration),duration,barColor);
        phaseLabel.Text=sprintf('%s | siguiente aviso en %.1f s | %d muestras',...
            stage,max(0,stageRemaining),n);
        if n>0
            first=max(1,n-199);
            tail=double(m.emg_log(first:n,:));
            t=double(m.timeEMG_log(first:n));
            t=t(:)-t(1);
            for traceIndex=1:8
                set(traces(traceIndex),'XData',t,...
                    'YData',tail(:,traceIndex));
            end
        end
        if elapsed>=duration, finishTrial(); end
        catch err
            if ~myoReady(), myoLost();
            else
                recording=false;
                if ~isempty(uiTimer) && isvalid(uiTimer), stop(uiTimer); end
                phaseLabel.Text=['Error de lectura: ' err.message];
                stopButton.Enable='off'; repeatButton.Enable='on';
            end
        end
    end

    function finishTrial()
        if ~recording, return; end
        if ~myoReady(), myoLost(); return; end
        recording=false; stop(uiTimer); m.stopStreaming();
        wallEnd=datetime('now','TimeZone','UTC');
        trialEmg=double(m.emg_log); trialTime=double(m.timeEMG_log(:));
        preview=~isempty(trialTime);
        stopButton.Enable='off';
        setProgress(protocol.duration_s(trialIndex),protocol.duration_s(trialIndex),...
            [0.35 0.75 0.45]);
        if preview
            instruction.Text='TOMA LISTA: revisa las graficas. Pulsa Guardar y seguir o Repetir ensayo.';
            phaseLabel.Text=sprintf('%d muestras capturadas. Esta toma todavia no esta guardada.',...
                numel(trialTime));
            timelineLabel.Text='Grabacion terminada. Elige Guardar y seguir o Repetir ensayo.';
            repeatButton.Enable='on'; saveButton.Enable='on';
        else
            instruction.Text='No llegaron muestras. Pulsa Repetir ensayo.';
            phaseLabel.Text='La toma no se guardo.';
            repeatButton.Enable='on';
        end
    end

    function stopTrial(~,~)
        if ~recording && ~countingDown, return; end
        wasRecording=recording;
        recording=false;
        countingDown=false;
        if ~isempty(uiTimer) && isvalid(uiTimer), stop(uiTimer); end
        if wasRecording && myoReady()
            try
                m.stopStreaming(); m.clearLogs();
            catch
                myoLost(); return;
            end
        elseif ~myoReady()
            myoLost(); return;
        end
        trialEmg=[]; trialTime=[]; preview=false;
        stopButton.Enable='off'; repeatButton.Enable='on'; saveButton.Enable='off';
        instruction.Text='Toma descartada. Pulsa Repetir ensayo cuando estes listo.';
        phaseLabel.Text='No se guardo ningun dato de esta toma.';
        timelineLabel.Text='Toma descartada. Pulsa Repetir ensayo para volver a prepararla.';
        setProgress(0,protocol.duration_s(trialIndex),[0.35 0.65 0.95]);
    end

    function repeatTrial(~,~)
        if recording, stopTrial([],[]); end
        preview=false; trialEmg=[]; trialTime=[];
        showTrial();
    end

    function saveTrial(~,~)
        if ~preview || recording, return; end
        p=protocol(trialIndex,:);
        try
            row=save_manual_trial(c,root,p,trialIndex,trialEmg,trialTime,...
                onsetSample,switchSample,wallStart,wallEnd);
            manifestPath=fullfile(root,'manifest.csv');
            if isempty(manifest), manifest=row; else, manifest=[manifest;row]; end
            writetable(manifest,manifestPath);
            save(fullfile(root,'session.mat'),'manifest','protocol','c');
            old=savedTable.Data;
            if row.usable, quality='OK'; else, quality='Revisar'; end
            old(end+1,:)={trialIndex,trialName(char(p.pattern)),row.samples,quality};
            savedTable.Data=old;
            planStatus.Text=sprintf('%s | %s | %d de %d tomas guardadas',...
                c.subject_id,c.dataset_split,trialIndex,height(protocol));
            preview=false; trialEmg=[]; trialTime=[];
            trialIndex=trialIndex+1;
            showTrial();
        catch err
            uialert(fig,err.message,'Error al guardar');
        end
    end

    function setProgress(elapsed,duration,barColor)
        elapsed=max(0,min(elapsed,duration));
        pos=progressFill.Position;
        pos(3)=max(1,1345*elapsed/duration);
        progressFill.Position=pos;
        progressFill.BackgroundColor=barColor;
        timeLabel.Text=sprintf('%.1f / %.1f s',elapsed,duration);
    end

    function playCue(frequency)
        try
            rate=8000; t=(0:round(0.09*rate)-1)/rate;
            sound(0.15*sin(2*pi*frequency*t),rate);
        catch
            % El texto y la barra siguen funcionando si no hay audio.
        end
    end

    function ready=myoReady()
        ready=~isempty(mm) && isvalid(mm) && ~isempty(m) && isvalid(m);
    end

    function onMyoDeleted(~,evt)
        if closing, return; end
        if ~isempty(evt.fatalErrorSource)
            myoLost();
        end
    end

    function myoLost()
        recording=false; countingDown=false;
        preview=false; trialEmg=[]; trialTime=[];
        if ~isempty(uiTimer) && isvalid(uiTimer), stop(uiTimer); end
        mm=[]; m=[];
        if ~isvalid(fig), return; end
        startButton.Enable='off'; stopButton.Enable='off';
        repeatButton.Enable='off'; saveButton.Enable='off';
        connectButton.Enable='on';
        disconnectButton.Enable='off';
        subject.Editable='on'; arm.Enable='on'; split.Enable='on'; reps.Editable='on';
        instruction.Text='Myo desconectado. Revisa Myo Connect y pulsa Conectar Myo.';
        phaseLabel.Text='La toma actual se descarto. Los ensayos ya guardados siguen en disco.';
        timelineLabel.Text='Sin conexion. No se esta grabando.';
        if ~isempty(protocol) && trialIndex<=height(protocol)
            setProgress(0,protocol.duration_s(trialIndex),[0.35 0.65 0.95]);
        end
    end

    function releaseCapture()
        if closing, return; end
        closing=true;
        if recording || countingDown
            wasRecording=recording;
            countingDown=false;
            recording=false;
            if wasRecording && myoReady()
                try
                    m.stopStreaming();
                catch
                end
            end
        end
        if ~isempty(uiTimer) && isvalid(uiTimer), stop(uiTimer); delete(uiTimer); end
        if ~isempty(mm) && isvalid(mm)
            try
                delete(mm);
            catch
            end
        end
    end

    function closeFigure(~,~)
        releaseCapture();
        delete(fig);
    end
end

function name=trialName(pattern)
switch pattern
    case 'relax', name='Reposo';
    case 'close', name='Cerrar';
    case 'open', name='Abrir';
    case 'close_then_open', name='Cerrar y abrir';
    case 'open_then_close', name='Abrir y cerrar';
    otherwise, name=pattern;
end
end

function textOut=cue(pattern,isRecording,isSecond)
if nargin<3, isSecond=false; end
switch pattern
    case 'relax'
        if isRecording
            textOut='REPOSO: deja mano y antebrazo sueltos durante 5 s.';
        else
            textOut='Primera toma: deja la mano suelta para calibrar el reposo.';
        end
    case 'open'
        if isRecording
            textOut='AHORA ABRE la mano desde tu posicion comoda.';
        else
            textOut='Toma ABRIR: mano suelta, luego abre al aviso.';
        end
    case 'close'
        if isRecording
            textOut='AHORA CIERRA la mano desde tu posicion comoda.';
        else
            textOut='Toma CERRAR: mano suelta, luego cierra al aviso.';
        end
    case 'close_then_open'
        if isSecond
            textOut='CAMBIO: AHORA ABRE la mano.';
        elseif isRecording
            textOut='AHORA CIERRA. Al siguiente aviso, ABRE.';
        else
            textOut='Toma CERRAR Y ABRIR: mano suelta, cierra y luego abre.';
        end
    case 'open_then_close'
        if isSecond
            textOut='CAMBIO: AHORA CIERRA la mano.';
        elseif isRecording
            textOut='AHORA ABRE. Al siguiente aviso, CIERRA.';
        else
            textOut='Toma ABRIR Y CERRAR: mano suelta, abre y luego cierra.';
        end
end
end
