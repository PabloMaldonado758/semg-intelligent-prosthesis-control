function [direction,confidence,elapsedMs,loadMs] = predict_direction_time_llm(raw,checkpoint)
% MATLAB -> Python local compatible -> adaptacion Time-LLM entrenada.
validateattributes(raw,{'numeric'},{'size',[40 8],'finite'});
root=fileparts(fileparts(fileparts(mfilename('fullpath'))));
pythonExe=project_python();
cacheRoot=strtrim(getenv('ATIM_HF_HOME'));
if isempty(cacheRoot), cacheRoot=fullfile(root,'models','hf_cache'); end
setenv('HF_HOME',cacheRoot);
env=pyenv;
if env.Status=="NotLoaded"
    pyenv('Version',pythonExe);
elseif ~strcmpi(char(env.Executable),pythonExe)
    error('Ya se cargo otro Python. Reinicie MATLAB y vuelva a llamar a la funcion.');
end
persistent loaded loadedPath bridge
loadMs=0;
if isempty(loaded) || ~strcmp(loadedPath,checkpoint)
    loadClock=tic;
    moduleDir=fullfile(root,'agent-matlab','python');
    insert(py.sys.path,int32(0),moduleDir);
    bridge=py.importlib.reload(py.importlib.import_module('time_llm_direction'));
    loaded=bridge.load_for_matlab(checkpoint);
    loadedPath=checkpoint;
    loadMs=1000*toc(loadClock);
end
timer=tic;
output=bridge.predict_for_matlab(loaded,py.numpy.array(double(raw)));
values=double(py.array.array('d',output));
elapsedMs=toc(timer)*1000;
direction=values(1); confidence=values(2);
end
