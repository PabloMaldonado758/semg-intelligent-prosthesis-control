function [confirmed,detail]=agent_confirm_live_intent(m,c,modelFile,baseline,...
        expectedDirection,previousCursor)
% Reevalua la ventana mas reciente despues de esperar a LLM Studio.
confirmed=false;
detail='no llegaron 40 muestras nuevas despues de esperar al LLM';
deadline=tic;
while true
    % MyoMex obtiene los datos mediante un timer de MATLAB. Durante webwrite
    % ese timer queda pendiente; drawnow permite descargar su cola.
    drawnow;
    if ~isvalid(m), detail='Myo se desconecto durante la consulta'; return; end
    count=size(m.emg_log,1);
    if count>=previousCursor+c.window_samples, break; end
    if toc(deadline)>=1
        detail=sprintf('solo llegaron %d de %d muestras nuevas',...
            max(0,count-previousCursor),c.window_samples);
        return
    end
    pause(0.02);
end
raw=double(m.emg_log(count-c.window_samples+1:count,:));
if ~strcmp(c.model_mode,'baseline')
    [latestDirection,latestConfidence]=predict_direction_time_llm(raw,modelFile);
else
    [latestDirection,latestConfidence]=predict_direction_baseline(raw,baseline);
end
confirmed=latestDirection==expectedDirection && ...
    latestConfidence>=c.min_confidence;
if ~confirmed
    detail=sprintf('la intencion reciente es %d (confianza %.2f)',...
        latestDirection,latestConfidence);
else
    detail='intencion confirmada';
end
end
