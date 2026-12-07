function folder=crear_secuencia_niveles(numGestos,sesion)
% Crea una sesion de reproduccion para probar los niveles de la mano:
% numGestos cierres seguidos y luego numGestos aperturas, cada uno con su
% reposo inicial de 2 s. Usa ensayos reales de la repeticion 5 (no vistos en
% el entrenamiento del clasificador); un mismo ensayo se repite.
%
%   carpeta = crear_secuencia_niveles();      % 4 cierres + 4 aperturas
%   carpeta = crear_secuencia_niveles(2);     % 2 + 2 (basta con 3 niveles)
%
% Con niveles 0/50/100 y la mano en 0 %: 0→50→100 (los cierres extra se
% retienen por tope), luego 100→50→0. Con 0/25/50/75/100 recorre todos.
% Es una prueba de la logica del agente, no de generalizacion del clasificador.
if nargin<1 || isempty(numGestos), numGestos=4; end
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<2 || isempty(sesion)
    sesion=fullfile(root,'agent-matlab','dataset','P001','20261028_125439');
end
cerrar=fullfile(sesion,'trial_019_close.csv');
abrir=fullfile(sesion,'trial_018_open.csv');
assert(isfile(cerrar) && isfile(abrir),'Faltan trial_019_close/trial_018_open en %s',sesion);
folder=fullfile(root,'agent-matlab','dataset','secuencias',sprintf('niveles_%dx',numGestos));
if ~isfolder(folder), mkdir(folder); end
ids=strings(0,1); fuentes=strings(0,1);
for k=1:numGestos
    ids(end+1,1)=sprintf('paso_%02d_cerrar',k); fuentes(end+1,1)=cerrar; %#ok<AGROW>
end
for k=1:numGestos
    ids(end+1,1)=sprintf('paso_%02d_abrir',numGestos+k); fuentes(end+1,1)=abrir; %#ok<AGROW>
end
for k=1:numel(ids)
    copyfile(fuentes(k),fullfile(folder,ids(k)+".csv"));
end
manifest=table(ids,ones(numel(ids),1),zeros(numel(ids),1),fuentes,...
    'VariableNames',{'trial_id','usable','interrupted','source_csv'});
writetable(manifest,fullfile(folder,'manifest.csv'));
fprintf('Secuencia creada: %s (%d gestos). En la GUI: Elegir sesion... y esta carpeta.\n',...
    folder,numel(ids));
end
