function [samples,qc] = format_myo_trial(emg,timeMyo,durationS,minFraction)
% Conserva las muestras crudas MyoMex y marca problemas de calidad.
if nargin<4, minFraction=0.9; end
assert(size(emg,2)==8,'Se esperaban 8 canales sEMG.');
assert(numel(timeMyo)==size(emg,1),'EMG y tiempo tienen longitudes distintas.');
t = double(timeMyo(:)); x = double(emg);
assert(all(isfinite(x(:))) && all(isfinite(t)),'Muestras no finitas.');
assert(isempty(t) || all(diff(t)>0),'Tiempos MyoMex no crecientes.');
names = [{'time_myo_s'},arrayfun(@(k)sprintf('CH%d',k),0:7,'UniformOutput',false)];
samples = array2table([t,x],'VariableNames',names);
qc.sample_count = size(x,1);
qc.expected_count = round(200*durationS);
qc.expected_fraction = qc.sample_count/max(qc.expected_count,1);
qc.estimated_hz = NaN;
if numel(t)>1, qc.estimated_hz = (numel(t)-1)/(t(end)-t(1)); end
qc.saturated_fraction = mean(abs(x(:))>=0.99);
qc.usable = qc.expected_fraction>=minFraction && qc.saturated_fraction<0.05;
end
