function executable = project_python()
% Ejecutable de Python del clasificador Time-LLM.
% La deteccion y el guardado de la ruta estan en project_paths.m.
paths = project_paths();
executable = paths.python;
end
