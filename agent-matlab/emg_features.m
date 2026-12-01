function v = emg_features(raw,c)
% Orden: [MAV RMS WL ZC SSC] por canal, vector 1x40.
validateattributes(raw,{'numeric'},{'2d','ncols',8,'nrows',c.window_samples,'finite'});
x = double(raw); x = x - mean(x,1);
[b,a] = butter(4,c.band_hz/(c.fs/2),'bandpass');
x = filtfilt(b,a,x);
if c.notch_hz > 0
    wo = c.notch_hz/(c.fs/2); bw = wo/35;
    [bn,an] = iirnotch(wo,bw); x = filtfilt(bn,an,x);
end
d = diff(x); z = x(1:end-1,:).*x(2:end,:) < 0;
zc = sum(z & abs(d)>=c.zc_threshold,1);
ssc = sum(d(1:end-1,:).*d(2:end,:) < 0 & abs(d(1:end-1,:)-d(2:end,:))>=c.ssc_threshold,1);
v = reshape([mean(abs(x),1);sqrt(mean(x.^2,1));sum(abs(d),1);zc;ssc],1,[]);
end
