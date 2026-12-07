function trials=load_replay_trials(sourcePath,windowSamples)
% Lee un CSV o los ensayos validos de una carpeta, sin unir ventanas.
sourcePath=char(sourcePath);
if isfile(sourcePath)
    files={sourcePath};
elseif isfolder(sourcePath)
    manifestPath=fullfile(sourcePath,'manifest.csv');
    if isfile(manifestPath)
        manifest=read_manifest(manifestPath);
        good=true(height(manifest),1);
        if ismember('usable',manifest.Properties.VariableNames)
            good=good & double(manifest.usable)==1;
        end
        if ismember('interrupted',manifest.Properties.VariableNames)
            good=good & double(manifest.interrupted)==0;
        end
        ids=manifest.trial_id(good);
        files=cellstr(fullfile(sourcePath,ids+'.csv'));
    else
        listing=dir(fullfile(sourcePath,'trial_*.csv'));
        [~,order]=sort({listing.name}); listing=listing(order);
        files=fullfile({listing.folder},{listing.name});
    end
else
    error('No existe el CSV ni la carpeta de sesion: %s',sourcePath);
end
assert(~isempty(files),'No hay ensayos CSV validos en la carpeta.');
trials=struct('id',{},'path',{},'raw',{},'direction',{},'windows',{});
channels=cellstr(compose('CH%d',0:7));
for j=1:numel(files)
    assert(isfile(files{j}),'Falta un ensayo del manifiesto: %s',files{j});
    data=readtable(files{j},'TextType','string');
    assert(all(ismember(channels,data.Properties.VariableNames)),...
        'Faltan canales CH0-CH7 en %s',files{j});
    raw=table2array(data(:,channels));
    n=floor(size(raw,1)/windowSamples);
    if n<1, continue; end
    direction=nan(size(raw,1),1);
    if ismember('direction',data.Properties.VariableNames)
        direction=double(data.direction);
    end
    [~,id]=fileparts(files{j});
    trials(end+1)=struct('id',id,'path',files{j},...
        'raw',raw,'direction',direction,'windows',n); %#ok<AGROW>
end
assert(~isempty(trials),'Ningun ensayo tiene una ventana sEMG completa.');
end

function manifest=read_manifest(manifestPath)
% Lectura tolerante: delimitador fijo, nombres originales y sin marcas
% invisibles (BOM) al inicio de la cabecera, p. ej. tras guardar en Excel.
opts=detectImportOptions(manifestPath,'Delimiter',',','FileType','text');
opts.VariableNamingRule='preserve';
opts=setvartype(opts,'string');
manifest=readtable(manifestPath,opts);
names=manifest.Properties.VariableNames;
clean=lower(regexprep(names,'^[^A-Za-z]+',''));
for wanted={'trial_id','usable','interrupted'}
    index=find(strcmp(clean,wanted{1}),1);
    if ~isempty(index), manifest.Properties.VariableNames{index}=wanted{1}; end
end
assert(ismember('trial_id',manifest.Properties.VariableNames),...
    'El manifiesto %s no contiene trial_id. Columnas leidas: %s',...
    manifestPath,strjoin(names,', '));
end
