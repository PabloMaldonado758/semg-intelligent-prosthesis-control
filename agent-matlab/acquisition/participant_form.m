function info=participant_form(outputRoot,defaults)
% Ficha del participante antes de conectar el Myo (ventana modal).
% Devuelve un struct con los datos o [] si se cancela. No guarda nombres:
% solo el codigo seudonimo y datos no identificativos de la colocacion.
if nargin<2, defaults=struct(); end
info=[];
navy=[0 42 92]/255; muted=[0.42 0.46 0.52]; bg=[0.95 0.96 0.98];
code=next_participant_code(outputRoot);
if isfield(defaults,'subject_id') && ~isempty(defaults.subject_id), code=char(defaults.subject_id); end
arm='right'; if isfield(defaults,'arm'), arm=char(defaults.arm); end

% Protocolo unico de colocacion y postura (igual para todos los participantes).
placementText='Cara externa (dorsal) del antebrazo, logo alineado con el dedo medio';
postureText='Brazo junto al cuerpo, codo a 90 grados, pulgar hacia arriba';
dialog=uifigure('Name','Ficha del participante','Position',[200 60 640 740],...
    'Color',bg,'WindowStyle','modal','CloseRequestFcn',@onCancel);
formGrid=uigridlayout(dialog,[18 2],'RowHeight',[{28,52},repmat({28},1,11),{70,28,28,'1x',40}],...
    'ColumnWidth',{230,'1x'},'Padding',[18 14 18 14],'RowSpacing',7,'BackgroundColor',bg);
heading=uilabel(formGrid,'Text','Datos del participante (sin nombres)','FontSize',17,...
    'FontWeight','bold','FontColor',navy); place(heading,1,[1 2]);
note=uilabel(formGrid,'WordWrap','on','FontColor',muted,'Text',['Use solo el codigo. Nombre, ' ...
    'contacto y consentimiento firmado se guardan fuera del repositorio. El codigo sugerido es ' ...
    'el siguiente libre en dataset/.']); place(note,2,[1 2]);
codeField=field(3,'Codigo del participante',uieditfield(formGrid,'text','Value',code));
armField=field(4,'Brazo con el Myo',uidropdown(formGrid,'Items',{'Derecho','Izquierdo'},...
    'ItemsData',{'right','left'},'Value',arm));
dominantField=field(5,'Mano dominante',uidropdown(formGrid,'Items',{'Derecha','Izquierda','Ambas'},...
    'ItemsData',{'right','left','both'}));
ageField=field(6,'Rango de edad',uidropdown(formGrid,'Items',{'18-25','26-35','36-50','51 o mas'}));
sexField=field(7,'Sexo',uidropdown(formGrid,'Items',{'Femenino','Masculino','Otro','Prefiere no decir'}));
forearmField=field(8,'Perimetro del antebrazo (cm)',uieditfield(formGrid,'numeric',...
    'Limits',[10 60],'Value',25));
distanceField=field(9,'Distancia del codo al Myo (cm)',uieditfield(formGrid,'numeric',...
    'Limits',[0 25],'Value',5));
field(10,'Colocacion del Myo (fija)',uilabel(formGrid,'Text',placementText,...
    'FontWeight','bold','WordWrap','on'));
warmupField=field(11,'Calentamiento con el Myo puesto (min)',uieditfield(formGrid,'numeric',...
    'Limits',[0 30],'Value',3));
field(12,'Postura (fija)',uilabel(formGrid,'Text',postureText,'FontWeight','bold','WordWrap','on'));
fatigueField=field(13,'Fatiga percibida al inicio (0-10)',uieditfield(formGrid,'numeric',...
    'Limits',[0 10],'Value',0,'RoundFractionalValues','on'));
notesLabel=uilabel(formGrid,'Text','Notas (sin datos personales)','FontColor',navy);
place(notesLabel,14,1);
notesField=uitextarea(formGrid,'Value',{''}); place(notesField,14,2);
consent=uicheckbox(formGrid,'Text',['Consentimiento informado firmado y archivado fuera del repositorio ' ...
    '(obligatorio)'],'FontWeight','bold'); place(consent,15,[1 2]);
placementCheck=uicheckbox(formGrid,'Text',['Colocacion y postura verificadas como en la ' ...
    'animacion (obligatorio)'],'FontWeight','bold'); place(placementCheck,16,[1 2]);
checklist=uilabel(formGrid,'WordWrap','on','FontColor',muted,'VerticalAlignment','top','Text',...
    ['Antes de conectar: piel limpia y seca; Myo en la parte mas gruesa del antebrazo, cerca del ' ...
     'codo, con el logo en la cara externa alineado con el dedo medio; brazo junto al cuerpo, codo ' ...
     'a 90 grados y pulgar hacia arriba; en reposo los dedos quedan ligeramente flexionados; 2-5 min ' ...
     'de calentamiento con el brazalete puesto; Myo Connect sincronizado. Recuerde descansos de ' ...
     '~30 s entre bloques.']);
place(checklist,17,[1 2]);
buttons=uigridlayout(formGrid,[1 2],'ColumnWidth',{'1x','1x'},'Padding',[0 0 0 0],'BackgroundColor',bg);
place(buttons,18,[1 2]);
cancelButton=uibutton(buttons,'Text','Cancelar','ButtonPushedFcn',@onCancel);
place(cancelButton,1,1);
okButton=uibutton(buttons,'Text','Continuar y conectar','FontWeight','bold',...
    'BackgroundColor',navy,'FontColor',[1 1 1],'ButtonPushedFcn',@onAccept);
place(okButton,1,2);
uiwait(dialog);

    function component=field(row,labelText,component)
        label=uilabel(formGrid,'Text',labelText,'FontColor',navy); place(label,row,1);
        place(component,row,2);
    end

    function onAccept(~,~)
        codeValue=strtrim(codeField.Value);
        if isempty(regexp(codeValue,'^[A-Za-z0-9_-]+$','once'))
            uialert(dialog,'Use solo letras, numeros, guion o guion bajo en el codigo.','Codigo');
            return
        end
        if ~consent.Value
            uialert(dialog,'Confirme el consentimiento informado antes de capturar.','Consentimiento');
            return
        end
        if ~placementCheck.Value
            uialert(dialog,'Verifique la colocacion del Myo y la postura antes de capturar.','Colocacion');
            return
        end
        notes=strtrim(strjoin(notesField.Value,' '));
        info=struct('subject_id',codeValue,'arm',armField.Value,...
            'dominant_hand',dominantField.Value,'age_range',ageField.Value,...
            'sex',sexField.Value,'forearm_circumference_cm',forearmField.Value,...
            'myo_distance_from_elbow_cm',distanceField.Value,...
            'myo_orientation',placementText,'warmup_min',warmupField.Value,...
            'posture',postureText,'fatigue_start_0_10',fatigueField.Value,...
            'consent_confirmed',true,'notes',notes);
        delete(dialog);
    end

    function onCancel(~,~)
        info=[];
        delete(dialog);
    end
end

function code=next_participant_code(outputRoot)
% Siguiente codigo P### libre en la carpeta de datos.
code='P001';
if ~isfolder(outputRoot), return; end
items=dir(fullfile(outputRoot,'P*'));
numbers=[];
for k=1:numel(items)
    token=regexp(items(k).name,'^P(\d{3})$','tokens','once');
    if items(k).isdir && ~isempty(token), numbers(end+1)=str2double(token{1}); end %#ok<AGROW>
end
if ~isempty(numbers), code=sprintf('P%03d',max(numbers)+1); end
end

function place(component,row,column)
component.Layout.Row=row; component.Layout.Column=column;
end
