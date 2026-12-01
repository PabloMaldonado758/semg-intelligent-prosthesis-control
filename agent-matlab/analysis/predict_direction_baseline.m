function [direction,confidence] = predict_direction_baseline(raw,model)
% Prediccion de una ventana 40x8 con el baseline guardado.
v=emg_features(raw,model.c);
z=(log1p(max(v,0))-model.mu)./model.scale;
d=zeros(1,3);
for j=1:3
    d(j)=sum((z-model.center(j,:)).^2./model.variance);
end
[sorted,idx]=sort(d);
direction=model.classes(idx(1));
confidence=max(0,min(1,(sorted(2)-sorted(1))/max(sorted(2),eps)));
end
