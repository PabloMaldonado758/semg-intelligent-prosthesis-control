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
mm=[]; m=[]; uiTimer=[]; recording=false; countingDown=false;
preview=false; closing=false; countdownStart=[]; lastCount=4;
c=[]; protocol=[]; trialIndex=1; root=''; startTic=[];
onsetSample=NaN; switchSample=NaN; wallStart=[]; wallEnd=[]; trialEmg=[]; trialTime=[];
manifest=[];
navy=[0 42 92]/255; red=[238 46 36]/255;
yellow=[253 190 87]/255;
pageBg=[0.933 0.945 0.965]; cardBorder=[0.84 0.87 0.91];
muted=[0.36 0.40 0.47]; green=[0.14 0.59 0.35]; orange=[0.86 0.50 0.07];
restBlue=[0.18 0.50 0.82];
if embedded, host.BackgroundColor=pageBg; else, fig.Color=pageBg; end

% ---------- Encabezado ----------
header=uipanel(host,'Position',[0 862 1400 68],'BorderType','none','BackgroundColor',[1 1 1]);
uipanel(host,'Position',[0 859 1400 3],'BorderType','none','BackgroundColor',yellow);
logoPath=fullfile(fileparts(fileparts(mfilename('fullpath'))),'assets',...
    'logo-epn-alan-turing.png');
if isfile(logoPath)
    uiimage(header,'ImageSource',logoPath,'ScaleMethod','fit','Position',[20 8 210 52],...
        'AltText','Escuela Politécnica Nacional y Laboratorio Alan Turing');
end
uilabel(header,'Text','Captura sEMG · Estudio de intención de apertura y cierre',...
    'FontSize',20,'FontWeight','bold','FontColor',navy,'Position',[250 30 880 30]);
uilabel(header,'Text','Myo Armband · 8 canales a 200 Hz · cada toma se revisa antes de guardarse',...
    'FontSize',12,'FontColor',muted,'Position',[250 8 880 20]);
connLabel=uilabel(header,'Text','●  Myo desconectado','FontSize',13,'FontWeight','bold',...
    'FontColor',[1 1 1],'BackgroundColor',[0.55 0.58 0.64],...
    'HorizontalAlignment','center','Position',[1170 19 205 30]);

% ---------- 1. Sesion y participante ----------
setupCard=makeCard(host,[20 778 1360 72],'1   Sesión y participante','');
uilabel(setupCard,'Text','Participante','FontColor',muted,'Position',[16 10 85 26]);
subject=uieditfield(setupCard,'text','Value','P001','Position',[100 9 120 28]);
uilabel(setupCard,'Text','Brazo','FontColor',muted,'Position',[240 10 45 26]);
arm=uidropdown(setupCard,'Items',{'right','left'},'Position',[285 9 100 28]);
uilabel(setupCard,'Text','Conjunto','FontColor',muted,'Position',[405 10 65 26]);
split=uidropdown(setupCard,'Items',{'Entrenamiento','Validación','Prueba final'},...
    'ItemsData',{'train','validation','test'},'Value','train','Position',[470 9 160 28]);
uilabel(setupCard,'Text','Repeticiones','FontColor',muted,'Position',[650 10 90 26]);
reps=uieditfield(setupCard,'numeric','Value',5,'Limits',[1 20],...
    'RoundFractionalValues','on','Position',[740 9 60 28]);
uilabel(setupCard,'Text','Al conectar se abre la ficha del participante (consentimiento y colocación).',...
    'FontSize',11,'FontColor',muted,'WordWrap','on','Position',[818 6 250 34]);
connectButton=uibutton(setupCard,'push','Text','Conectar Myo','Position',[1078 7 130 34],...
    'BackgroundColor',navy,'FontColor',[1 1 1],'FontWeight','bold',...
    'ButtonPushedFcn',@connectMyo);
disconnectButton=uibutton(setupCard,'push','Text','Desconectar','Position',[1216 7 128 34],...
    'Enable','off','BackgroundColor',red,'FontColor',[1 1 1],'FontWeight','bold',...
    'ButtonPushedFcn',@disconnectMyo);

% ---------- 2. Consigna del ensayo ----------
cueCard=makeCard(host,[20 486 900 282],'2   Consigna del ensayo','');
phaseChip=uilabel(cueCard,'Text','SIN CONEXIÓN','FontSize',12,'FontWeight','bold',...
    'FontColor',[1 1 1],'BackgroundColor',[0.55 0.58 0.64],...
    'HorizontalAlignment','center','Position',[724 247 160 26]);
instruction=uilabel(cueCard,'Text','1. Conecta el brazalete en Myo Connect.  2. Pulsa Conectar Myo.',...
    'FontSize',22,'FontWeight','bold','FontColor',navy,'WordWrap','on',...
    'VerticalAlignment','top','Position',[16 166 868 74]);
phaseLabel=uilabel(cueCard,'Text','Sin conexión. Todavía no se está grabando.','FontSize',14,...
    'Position',[16 138 868 26]);
timelineLabel=uilabel(cueCard,'Text','Primero: calibración de reposo (5 s).',...
    'FontSize',13,'FontColor',muted,'WordWrap','on','Position',[16 104 868 32]);
progressWidth=868;
uipanel(cueCard,'Position',[16 70 progressWidth 28],'BorderType','none',...
    'BackgroundColor',[0.88 0.90 0.93]);
progressFill=uipanel(cueCard,'Position',[16 70 1 28],'BorderType','none',...
    'BackgroundColor',[0.35 0.65 0.95]);
timeLabel=uilabel(cueCard,'Text','0.0 / 5.0 s','FontSize',13,'FontWeight','bold',...
    'FontColor',navy,'HorizontalAlignment','center','Position',[360 70 180 28]);
startButton=uibutton(cueCard,'push','Text','▶  Iniciar ensayo','Position',[16 14 205 44],...
    'BackgroundColor',navy,'FontColor',[1 1 1],'FontSize',14,'FontWeight','bold',...
    'Enable','off','ButtonPushedFcn',@startTrial);
stopButton=uibutton(cueCard,'push','Text','■  Detener y descartar','Position',[231 14 205 44],...
    'BackgroundColor',red,'FontColor',[1 1 1],'FontSize',13,...
    'Enable','off','ButtonPushedFcn',@stopTrial);
repeatButton=uibutton(cueCard,'push','Text','↺  Repetir ensayo','Position',[446 14 205 44],...
    'BackgroundColor',yellow,'FontColor',navy,'FontSize',13,...
    'Enable','off','ButtonPushedFcn',@repeatTrial);
saveButton=uibutton(cueCard,'push','Text','✔  Guardar y seguir','Position',[661 14 223 44],...
    'BackgroundColor',green,'FontColor',[1 1 1],'FontSize',14,'FontWeight','bold',...
    'Enable','off','ButtonPushedFcn',@saveTrial);

% ---------- Animacion del gesto ----------
gestureCard=makeCard(host,[932 486 448 282],'Gesto a realizar','');
gestureDir=fullfile(fileparts(fileparts(mfilename('fullpath'))),'assets','gestos');
gestureImage=uiimage(gestureCard,'Position',[10 8 428 236],'ScaleMethod','fit',...
    'AltText','Animación del gesto solicitado');

% ---------- 3. Senales sEMG ----------
signalCard=makeCard(host,[20 20 1010 454],'3   Señales sEMG en vivo',...
    'Ocho canales normalizados · último segundo de la toma');
palette=lines(8); traces=gobjects(1,8); channelAxes=gobjects(1,8);
for channel=1:8
    col=mod(channel-1,4); row=floor((channel-1)/4);
    ax=uiaxes(signalCard,'Position',[10+247*col 206-198*row 240 192]);
    channelAxes(channel)=ax;
    ax.Color=[1 1 1]; ax.XColor=[0.45 0.48 0.54]; ax.YColor=[0.45 0.48 0.54];
    ax.FontSize=9; ax.GridAlpha=0.12; ax.Box='off'; ax.TickDir='out';
    title(ax,sprintf('CH%d',channel-1),'FontSize',11,'FontWeight','bold','Color',navy);
    if row==1, xlabel(ax,'Tiempo (s)'); end
    if col==0, ylabel(ax,'Amplitud'); end
    traces(channel)=plot(ax,nan,nan,'Color',palette(channel,:),'LineWidth',1.1);
    xlim(ax,[0 1]); ylim(ax,[-1 1]); yticks(ax,[-1 0 1]); grid(ax,'on');
end

% ---------- 4. Progreso de la sesion ----------
statsCard=makeCard(host,[1042 20 338 454],'4   Progreso de la sesión','');
planStatus=uilabel(statsCard,'Text','Conecta el Myo para cargar el plan de la sesión.',...
    'FontColor',navy,'FontWeight','bold','WordWrap','on','Position',[16 380 306 38]);
savedValue=statTile(statsCard,[16 300],'0 / 0','Tomas guardadas',navy);
okValue=statTile(statsCard,[172 300],'0','Calidad OK',green);
weakValue=statTile(statsCard,[16 230],'0','Gesto débil o a revisar',orange);
timeValue=statTile(statsCard,[172 230],'--','Minutos restantes',restBlue);
uilabel(statsCard,'Text','Últimas tomas','FontWeight','bold','FontColor',navy,...
    'Position',[16 198 300 22]);
savedList=uilistbox(statsCard,'Items',{},'Position',[16 56 306 140],'FontSize',12,...
    'FontName','Consolas');
pathLabel=uilabel(statsCard,'Text','Salida: pendiente','FontSize',10,'FontColor',muted,...
    'WordWrap','on','VerticalAlignment','top','Position',[16 6 306 46]);
showGesture('relax',false);

    function connectMyo(~,~)
        if myoReady(), return; end
        if ~isempty(uiTimer) && isvalid(uiTimer)
            stop(uiTimer); delete(uiTimer); uiTimer=[];
        end
        c=dataset_config(); c.subject_id=strtrim(subject.Value);
        c.arm=arm.Value; c.repetitions=reps.Value;
        % Ficha del participante (codigo, colocacion del Myo, consentimiento).
        participant=participant_form(c.output_root,struct('arm',arm.Value));
        if isempty(participant)
            instruction.Text='Captura cancelada: complete la ficha del participante para conectar.';
            return
        end
        subject.Value=participant.subject_id; arm.Value=participant.arm;
        c.subject_id=participant.subject_id; c.arm=participant.arm; c.participant=participant;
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
            trialIndex=1; savedList.Items={};
            root=fullfile(c.output_root,c.subject_id,c.session_id);
            if ~isfolder(root), mkdir(root); end
            sessionInfo=struct('subject_id',c.subject_id,'session_id',c.session_id,...
                'dataset_split',c.dataset_split,'arm',c.arm,...
                'repetitions',c.repetitions,'planned_trials',height(protocol),...
                'sample_rate_hz',200,'label_source','human_instruction',...
                'encoder_available',false,'participant',c.participant,...
                'protocol',struct('relax_s',c.relax_duration_s,'pre_relax_s',c.pre_relax_s,...
                'movement_s',c.movement_duration_s,'reversal_s',c.reversal_duration_s,...
                'transition_margin_s',c.transition_margin_s));
            writelines(jsonencode(sessionInfo,'PrettyPrint',true),fullfile(root,'session_info.json'));
            append_participant_index(c);
            pathLabel.Text=['Salida: ' root];
            uiTimer=timer('ExecutionMode','fixedSpacing','Period',0.1,...
                'TimerFcn',@tick);
            connectButton.Enable='off'; subject.Editable='off';
            disconnectButton.Enable='on';
            arm.Enable='off'; split.Enable='off'; reps.Editable='off';
            planStatus.Text=sprintf('%s | %s | 0 de %d tomas guardadas',...
                c.subject_id,c.dataset_split,height(protocol));
            setConnection(true);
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
        setConnection(false);
        instruction.Text='Myo desconectado. Puedes conectarlo para una sesion nueva.';
        phaseLabel.Text='Las tomas guardadas permanecen en disco.';
        timelineLabel.Text='Sin conexion. No se esta grabando.';
    end

    function showTrial()
        if trialIndex>height(protocol)
            instruction.Text='Sesion completa. Todas las tomas aprobadas estan guardadas.';
            phaseLabel.Text=session_summary_text();
            timelineLabel.Text='Captura finalizada.';
            setChip('SESIÓN COMPLETA',green); updateStats();
            startButton.Enable='off'; repeatButton.Enable='off';
            saveButton.Enable='off'; return;
        end
        planStatus.Text=sprintf('%s | %s | %d de %d tomas | quedan ~%.0f min',...
            c.subject_id,c.dataset_split,trialIndex-1,height(protocol),remaining_minutes());
        pattern=char(protocol.pattern(trialIndex));
        instruction.Text=cue(pattern,false);
        showGesture(pattern,false);
        setChip('LISTO',[0.45 0.50 0.58]); updateStats();
        timelineLabel.FontColor=muted;
        if trialIndex>2 && protocol.repetition(trialIndex)~=protocol.repetition(trialIndex-1)
            instruction.Text=sprintf('DESCANSO: relaja el brazo unos %d s. Luego: %s',...
                round(c.block_rest_s),instruction.Text);
        end
        if strcmp(pattern,'relax')
            phaseLabel.Text=sprintf('Ensayo %d de %d | Calibracion inicial | Pulsa Iniciar ensayo.',...
                trialIndex,height(protocol));
        else
            phaseLabel.Text=sprintf('Ensayo %d de %d | Repeticion %d | Pulsa Iniciar ensayo cuando estes listo.',...
                trialIndex,height(protocol),protocol.repetition(trialIndex));
        end
        if strcmp(pattern,'relax')
            timelineLabel.Text=sprintf('Azul: reposo durante %g s. La cuenta regresiva ocurre antes de grabar.',...
                c.relax_duration_s);
        elseif contains(pattern,'then')
            timelineLabel.Text=sprintf(['Azul: reposo %g s  |  Verde: primer gesto %g s  |  ' ...
                'Naranja: segundo gesto %g s. Manten cada gesto hasta el aviso.'],...
                c.pre_relax_s,c.reversal_duration_s/2,c.reversal_duration_s/2);
        else
            timelineLabel.Text=sprintf('Azul: reposo %g s  |  Verde: gesto %g s, mantenlo hasta el final.',...
                c.pre_relax_s,c.movement_duration_s);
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
        setChip('CUENTA ATRÁS',orange);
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
            showGesture(char(protocol.pattern(trialIndex)),true);
            if protocol.kind(trialIndex)=="relax"
                instruction.Text=cue('relax',true);
            else
                instruction.Text=sprintf('REPOSO: deja la mano en posicion comoda y suelta durante %g s.',...
                    c.pre_relax_s);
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
        setChip(['● ' stage],barColor*0.85);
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
            setChip('REVISAR TOMA',navy);
            phaseLabel.Text=sprintf('%d muestras capturadas. Esta toma todavia no esta guardada.',...
                numel(trialTime));
            [ratio,restRms]=trial_activation(trialEmg,onsetSample);
            pattern=char(protocol.pattern(trialIndex));
            if strcmp(pattern,'relax')
                timelineLabel.Text=sprintf('Reposo: RMS medio %.3f. Debe verse plano en las 8 graficas.',restRms);
                timelineLabel.FontColor=muted;
            elseif isnan(ratio) || ratio<c.min_activation_ratio
                timelineLabel.Text=sprintf(['GESTO DEBIL: activacion %.1fx el reposo (minimo %.1fx). ' ...
                    'Recomendado: Repetir ensayo con un gesto mas firme y sostenido.'],ratio,c.min_activation_ratio);
                timelineLabel.FontColor=[0.8 0.1 0.1];
            else
                timelineLabel.Text=sprintf('Calidad OK: activacion %.1fx el reposo. Guardar y seguir.',ratio);
                timelineLabel.FontColor=[0.1 0.5 0.2];
            end
            repeatButton.Enable='on'; saveButton.Enable='on';
        else
            instruction.Text='No llegaron muestras. Pulsa Repetir ensayo.';
            setChip('SIN DATOS',red);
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
        setChip('DESCARTADA',red);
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
            if ~row.usable, quality='⚠ Revisar';
            elseif row.weak_gesture, quality='◐ Débil';
            else, quality='✔ OK'; end
            savedList.Items=[{sprintf('#%02d  %-15s %s',trialIndex,...
                trialName(char(p.pattern)),quality)},savedList.Items];
            planStatus.Text=sprintf('%s | %s | %d de %d tomas guardadas',...
                c.subject_id,c.dataset_split,trialIndex,height(protocol));
            timelineLabel.FontColor=muted;
            preview=false; trialEmg=[]; trialTime=[];
            trialIndex=trialIndex+1;
            showTrial();
        catch err
            uialert(fig,err.message,'Error al guardar');
        end
    end

    function showGesture(pattern,restart)
        % Muestra el GIF del gesto; al iniciar la grabacion lo reinicia para
        % que la animacion (reposo + gesto) coincida con la toma.
        gifPath=fullfile(gestureDir,[pattern '.gif']);
        if ~isfile(gifPath)
            gestureImage.Visible='off'; return
        end
        gestureImage.Visible='on';
        try
            if restart || ~strcmp(char(gestureImage.ImageSource),gifPath)
                gestureImage.ImageSource=ones(2,2,3);
                drawnow limitrate;
                gestureImage.ImageSource=gifPath;
            end
        catch
            gestureImage.Visible='off';
        end
    end

    function setChip(chipText,color)
        if ~strcmp(phaseChip.Text,chipText), phaseChip.Text=chipText; end
        phaseChip.BackgroundColor=color;
    end

    function setConnection(isOn)
        if isOn
            connLabel.Text='●  Myo conectado'; connLabel.BackgroundColor=green;
        else
            connLabel.Text='●  Myo desconectado'; connLabel.BackgroundColor=[0.55 0.58 0.64];
            setChip('SIN CONEXIÓN',[0.55 0.58 0.64]);
        end
    end

    function updateStats()
        if isempty(protocol), return; end
        nSaved=0; nOk=0; nWeak=0;
        if ~isempty(manifest)
            nSaved=height(manifest);
            weak=false(nSaved,1);
            if ismember('weak_gesture',manifest.Properties.VariableNames)
                weak=logical(manifest.weak_gesture);
            end
            usable=logical(manifest.usable);
            nOk=sum(usable & ~weak); nWeak=nSaved-nOk;
        end
        savedValue.Text=sprintf('%d / %d',nSaved,height(protocol));
        okValue.Text=sprintf('%d',nOk); weakValue.Text=sprintf('%d',nWeak);
        if trialIndex>height(protocol)
            timeValue.Text='0';
        else
            timeValue.Text=sprintf('~%.0f',remaining_minutes());
        end
    end

    function minutes=remaining_minutes()
        % Grabacion + ~12 s de revision por toma + descansos entre bloques.
        left=trialIndex:height(protocol);
        blocks=numel(unique(protocol.repetition(left)));
        minutes=(sum(protocol.duration_s(left))+12*numel(left)+...
            c.block_rest_s*max(0,blocks-1))/60;
    end

    function text=session_summary_text()
        if isempty(manifest), text='No se guardaron tomas.'; return; end
        usable=manifest.usable; weak=false(height(manifest),1);
        if ismember('weak_gesture',manifest.Properties.VariableNames), weak=manifest.weak_gesture; end
        text=sprintf(['Resumen: %d tomas, %d OK, %d con gesto debil, %d a revisar. Anote fatiga ' ...
            'final y cambios en la bitacora. Puede cerrar esta ventana.'],height(manifest),...
            sum(usable & ~weak),sum(usable & weak),sum(~usable));
    end

    function setProgress(elapsed,duration,barColor)
        elapsed=max(0,min(elapsed,duration));
        pos=progressFill.Position;
        pos(3)=max(1,progressWidth*elapsed/duration);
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
        setConnection(false);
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

function append_participant_index(c)
% Indice de participantes sin datos personales: dataset/participantes.csv.
info=c.participant;
row=table(string(c.subject_id),string(c.session_id),string(c.dataset_split),...
    string(char(datetime('now','Format','yyyy-MM-dd HH:mm'))),string(info.arm),...
    string(info.dominant_hand),string(info.age_range),string(info.sex),...
    info.forearm_circumference_cm,info.myo_distance_from_elbow_cm,...
    string(info.myo_orientation),info.warmup_min,string(info.posture),...
    info.fatigue_start_0_10,...
    'VariableNames',{'subject_id','session_id','dataset_split','fecha','brazo',...
    'mano_dominante','rango_edad','sexo','perimetro_antebrazo_cm','distancia_codo_cm',...
    'orientacion_myo','calentamiento_min','postura','fatiga_inicio'});
indexPath=fullfile(c.output_root,'participantes.csv');
try
    if isfile(indexPath)
        writetable(row,indexPath,'WriteMode','append','WriteVariableNames',false);
    else
        writetable(row,indexPath);
    end
catch err
    warning('Captura:Indice','No se pudo actualizar %s: %s',indexPath,err.message);
end
end

function panelHandle=makeCard(parentHandle,pos,heading,caption)
% Tarjeta blanca con titulo y subtitulo opcional.
panelHandle=uipanel(parentHandle,'Position',pos,'BackgroundColor',[1 1 1],...
    'BorderType','line');
try
    panelHandle.BorderColor=[0.84 0.87 0.91];
catch
    try
        panelHandle.HighlightColor=[0.84 0.87 0.91];
    catch
    end
end
uilabel(panelHandle,'Text',heading,'FontSize',14,'FontWeight','bold',...
    'FontColor',[0 42 92]/255,'Position',[16 pos(4)-34 600 24]);
if ~isempty(caption)
    uilabel(panelHandle,'Text',caption,'FontSize',11,'FontColor',[0.36 0.40 0.47],...
        'Position',[16 pos(4)-52 700 18]);
end
end

function valueLabel=statTile(parentHandle,xy,value,caption,color)
% Indicador: numero grande con su descripcion.
tile=uipanel(parentHandle,'Position',[xy 150 66],'BorderType','none',...
    'BackgroundColor',[0.957 0.965 0.98]);
uipanel(tile,'Position',[0 0 4 66],'BorderType','none','BackgroundColor',color);
valueLabel=uilabel(tile,'Text',value,'FontSize',24,'FontWeight','bold',...
    'FontColor',color,'Position',[14 26 130 34]);
uilabel(tile,'Text',caption,'FontSize',11,'FontColor',[0.36 0.40 0.47],...
    'Position',[14 4 134 20]);
end
