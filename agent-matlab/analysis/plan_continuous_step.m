function frame = plan_continuous_step(direction,state,dt,speedFractionPerSecond)
% Incrementos en cuentas de encoder, basados en posicion actual.
assert(ismember(direction,[-1 0 1]),'Direccion invalida.');
assert(dt>0 && dt<=1,'Periodo invalido.');
assert(speedFractionPerSecond>0 && speedFractionPerSecond<=1,'Velocidad invalida.');
if direction==0, frame='S'; return; end
letters='ABCDEF'; tokens=cell(1,6);
for j=1:6
    key=letters(j); lim=state.limits.(key);
    current=state.actuator_positions.(key);
    span=lim.max-lim.min;
    delta=max(1,round(speedFractionPerSecond*dt*span));
    target=round(min(lim.max,max(lim.min,current+direction*delta)));
    tokens{j}=sprintf('%c%d',key,target);
end
frame=strjoin(tokens,',');
end
