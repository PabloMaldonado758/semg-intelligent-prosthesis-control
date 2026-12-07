function [ratio,restRms,gestureRms]=trial_activation(emg,onsetSample,reactionSamples)
% Relacion de activacion de una toma: RMS medio del gesto / RMS medio del
% reposo previo. Se omiten las primeras muestras tras el aviso (reaccion).
% Una relacion baja (< 1.5) indica un gesto debil o un reposo con actividad.
if nargin<3, reactionSamples=60; end % 0.3 s a 200 Hz
ratio=NaN; restRms=NaN; gestureRms=NaN;
emg=double(emg);
if isempty(emg) || isnan(onsetSample) || onsetSample<20 || onsetSample>=size(emg,1)
    if ~isempty(emg), restRms=mean(sqrt(mean(emg.^2,1))); end
    return
end
rest=emg(1:onsetSample,:);
gesture=emg(min(size(emg,1),onsetSample+reactionSamples):end,:);
restRms=mean(sqrt(mean(rest.^2,1)));
gestureRms=mean(sqrt(mean(gesture.^2,1)));
ratio=gestureRms/max(restRms,1e-6);
end
