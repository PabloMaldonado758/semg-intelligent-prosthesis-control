# LLM remoto

El agente puede usar un LLM que corre en otro equipo o servidor, ademas de LM Studio u Ollama locales. Sirve cualquier servidor con API compatible con OpenAI y *tool calling*: LM Studio u Ollama en otra PC del laboratorio, vLLM, llama.cpp server o un servicio en la nube.

## 1. Preparar el servidor

- **LM Studio en otro equipo:** pestana Developer, activar *Serve on Local Network*. La URL queda `http://IP_DEL_SERVIDOR:1234/v1/chat/completions`.
- **Ollama:** iniciar con `OLLAMA_HOST=0.0.0.0` y usar `http://IP_DEL_SERVIDOR:11434/v1/chat/completions`.
- **vLLM:** iniciar con `--enable-auto-tool-choice` y un `--tool-call-parser` acorde al modelo; URL `http://IP:8000/v1/chat/completions`.
- El puerto debe estar abierto en el firewall del servidor. Fuera de la red del laboratorio, usar VPN o HTTPS.

## 2. Clave (si el servidor la pide)

La clave **no** se escribe en el codigo. Se lee, en este orden, de:

1. la variable de entorno `LLM_API_KEY` (en MATLAB: `setenv('LLM_API_KEY','...')` antes de abrir la GUI),
2. la variable `LM_API_TOKEN`,
3. el campo `"llm_api_key"` de `config_local.json` en la raiz del repositorio (ese archivo esta en `.gitignore`).

La clave se envia como `Authorization: Bearer ...` y nunca se guarda en los registros ni en los resumenes.

## 3. Usarlo en la GUI integrada

1. Pestana Servidor, **Proveedor y URL**: elegir *Servidor remoto*.
2. Escribir la URL del servidor (el valor inicial sale de `c.llm_remote_url` en `time_llm_config.m`).
3. *Actualizar modelos* lista los modelos de `/v1/models` e indica si hay clave configurada.
4. *Medir / preparar LLM* mide la latencia real, incluida la red.

Al elegir *Servidor remoto* los plazos suben a `c.llm_remote_timeout_s` (8 s) y `c.llm_remote_decision_timeout_s` (4 s). Si la latencia medida supera el plazo de decision, el agente mantiene la posicion: use un modelo pequeno (<= 8B, sin razonamiento) o una red mas rapida.

La GUI ofrece dos opciones: *Local (LM Studio)* y *Servidor remoto*. *Optimizar LM Studio* solo actua con la opcion local; con el servidor remoto, cargue el modelo en ese equipo (Load Model).

## 4. HTTPS con certificado propio

Si el servidor usa un certificado autofirmado, poner `c.llm_verify_certificate = false` en `time_llm_config.m` (solo en redes de confianza).

## Registro

El resumen de cada sesion guarda `proveedor_llm` y, con servidor remoto, `servidor_llm` (solo protocolo y host), para distinguir en el analisis las pruebas locales de las remotas.
