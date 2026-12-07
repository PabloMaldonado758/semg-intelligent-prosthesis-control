function c = dataset_config()
% Configuracion de una sesion de adquisicion etiquetada.
root = fileparts(fileparts(mfilename('fullpath')));
c.subject_id = 'P001';          % seudonimo, no nombre personal
c.dataset_split = 'train';     % train | validation | test; una sesion por conjunto
c.session_id = char(datetime('now','Format','yyyyMMdd_HHmmss'));
c.repetitions = 5;
c.relax_duration_s = 5;
c.pre_relax_s = 2; % reposo al comienzo de cada ensayo
c.movement_duration_s = 3; % gesto sostenido (en vivo la contraccion se mantiene)
c.reversal_duration_s = 4; % 2 s por cada direccion
c.transition_margin_s = 0.3; % muestras excluidas en torno al cambio de consigna
c.min_sample_fraction = 0.9;
c.min_activation_ratio = 1.5; % RMS gesto/reposo; menos se marca como gesto debil
c.block_rest_s = 30;           % descanso sugerido entre bloques de repeticion
c.output_root = fullfile(root,'dataset');
c.myo_mex_root = fullfile(fileparts(root),'vendor','MyoMex');
c.sdk_root = fullfile(fileparts(root),'vendor','myo-sdk-win-0.9.0');
c.state_source = 'none';       % primera etapa: solo Myo
c.state_url = 'http://127.0.0.1:8000';
c.state_timeout_s = 1;
c.arm = 'unknown';             % left | right
c.notes = '';
end
