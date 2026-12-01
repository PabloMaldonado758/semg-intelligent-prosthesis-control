function agent_hardware_preflight(c)
if ~strcmp(c.target,'hardware'), return; end
assert(c.enabled_hardware,'Habilite explicitamente la salida fisica.');
if strcmp(c.hardware_mode,'serial')
    assert(~isempty(strtrim(c.serial_port)),'Configure el puerto COM USB.');
    assert(strcmp(c.source,'myo_mex'),'Control USB: seleccione Myo en vivo, no reproduccion CSV.');
    assert(any(strcmp(c.planner_mode,{'validated','llm'})),'Planificador desconocido.');
    assert(isscalar(c.period_s)&&isfinite(c.period_s)&&c.period_s>0&&c.period_s<=1,...
        'Periodo USB invalido. El firmware original no tiene watchdog de movimiento.');
    selected=false;
    for key='ABCDF', selected=selected||agent_actuator_enabled(c,key); end
    assert(selected,'Seleccione al menos un motor.');
    for key='ABCDF'
        if ~agent_actuator_enabled(c,key), continue; end
        bounds=c.hardware_limits.(key); span=diff(bounds);
        deadband=c.serial_deadband_counts.(key);
        step=floor(c.speed_fraction_per_second*c.period_s*span+1e-9);
        minimumPercent=100*(deadband+1)/(c.period_s*span);
        assert(step>deadband,...
            ['El incremento de %s es %d cuentas; el firmware solo actua con error > %d. ' ...
             'Con periodo %.2f s, la velocidad de referencia minima es %.1f %%/s. ' ...
             'No se aumentara automaticamente ni se cambiara el cierre maximo.'],...
            key,step,deadband,c.period_s,minimumPercent);
    end
else
    assert(strcmp(c.hardware_mode,'http') && ~isempty(c.hardware_url),...
        'Configure hardware HTTP o USB serial. Bluetooth no implementado.');
    for key='ABCDF'
        assert(agent_actuator_enabled(c,key),...
            'El filtro de objetivos parciales esta disponible solo por USB serial.');
    end
end
end
