// Etapa 1 de banco: NO implementa ARM ni movimientos. No llevar puesta.
// Pines y shields heredados de Handi_EPN_V3_Web.ino; verificar en la PCB.
#include <Wire.h>
#include <Adafruit_MotorShield.h>
#include "ESP32Encoder.h"

Adafruit_MotorShield shield1(0x60), shield2(0x61);
Adafruit_DCMotor* motors[5];
ESP32Encoder encoders[5];
const int pinA[5] = {27, 25, 16, 18, 5};
const int pinB[5] = {14, 26, 17, 19, 23};
bool shieldsOk = false;
char rx[81];
size_t rxLength = 0;
bool discardLine = false;
unsigned long lastByteMs = 0;

void releaseOutputs() {
  for (int i = 0; i < 5; ++i) {
    if (motors[i]) {
      motors[i]->setSpeed(0);
      motors[i]->run(RELEASE);
    }
  }
  // Sin attach ni PWM: el servo no tiene feedback fisico independiente.
  pinMode(13, OUTPUT);
  digitalWrite(13, LOW);
}

void respond(unsigned long id, const char* command, bool ok, const char* error) {
  Serial.print("{\"protocol\":\"HANDI_USB_DIAG_V1\",\"id\":");
  Serial.print(id);
  Serial.print(",\"command\":\""); Serial.print(command);
  Serial.print("\",\"ok\":"); Serial.print(ok ? "true" : "false");
  Serial.print(",\"enabled\":false,\"calibrated\":false,\"servo_feedback\":false");
  Serial.print(",\"shields_ok\":"); Serial.print(shieldsOk ? "true" : "false");
  Serial.print(",\"error\":\""); Serial.print(error);
  Serial.print("\",\"uptime_ms\":"); Serial.print(millis());
  const char* keys[5] = {"A", "B", "C", "D", "F"};
  Serial.print(",\"positions\":{");
  for (int i = 0; i < 5; ++i) {
    if (i) Serial.print(',');
    Serial.print('"'); Serial.print(keys[i]); Serial.print("\":");
    char count[24];
    snprintf(count, sizeof(count), "%lld", (long long)encoders[i].getCount());
    Serial.print(count);
  }
  Serial.println("}}");
}

void processLine() {
  rx[rxLength] = '\0';
  char* space = strchr(rx, ' ');
  if (!space || space == rx || !space[1]) {
    releaseOutputs(); respond(0, "INVALID", false, "INVALID_FRAME"); return;
  }
  *space = '\0';
  unsigned long id = 0;
  for (char* p = space + 1; *p; ++p) {
    if (*p < '0' || *p > '9' || id > 100000UL) {
      releaseOutputs(); respond(0, "INVALID", false, "INVALID_ID"); return;
    }
    id = id * 10 + (*p - '0');
  }
  if (id == 0 || id > 1000000UL) {
    releaseOutputs(); respond(0, "INVALID", false, "INVALID_ID"); return;
  }
  if (!strcmp(rx, "STATUS")) {
    respond(id, "STATUS", true, "");
  } else if (!strcmp(rx, "S") || !strcmp(rx, "DISARM")) {
    releaseOutputs(); respond(id, rx, true, "");
  } else {
    releaseOutputs(); respond(id, "REJECTED", false, "MOVEMENT_DISABLED");
  }
}

void setup() {
  // Configurar la salida del servo antes de inicializar comunicaciones.
  pinMode(13, OUTPUT); digitalWrite(13, LOW);
  Serial.begin(115200);
  Wire.begin();
  Wire.setTimeOut(50);
  bool firstOk = shield1.begin();
  bool secondOk = shield2.begin();
  shieldsOk = firstOk && secondOk;
  motors[0] = shield1.getMotor(1);
  motors[1] = shield2.getMotor(2);
  motors[2] = shield2.getMotor(3);
  motors[3] = shield1.getMotor(2);
  motors[4] = shield2.getMotor(1);
  releaseOutputs();
  ESP32Encoder::useInternalWeakPullResistors = puType::up;
  for (int i = 0; i < 5; ++i) {
    encoders[i].attachSingleEdge(pinA[i], pinB[i]);
    encoders[i].clearCount(); // Referencia relativa al arranque, NO homing.
  }
}

void loop() {
  // Sin controlador de movimiento, WiFi, Bluetooth ni habilitacion de motores.
  // Recepcion acotada y no bloqueante; una trama parcial caduca en 250 ms.
  if ((rxLength || discardLine) && millis() - lastByteMs > 250) {
    rxLength = 0; discardLine = true;
  }
  int budget = 128;
  while (Serial.available() && budget-- > 0) {
    char c = (char)Serial.read(); lastByteMs = millis();
    if (c == '\n') {
      if (discardLine) {
        releaseOutputs(); respond(0, "INVALID", false, "FRAME_TOO_LONG_OR_EXPIRED");
      } else {
        // Acepta LF o CRLF, sin permitir CR dentro de la trama.
        if (rxLength && rx[rxLength - 1] == '\r') --rxLength;
        processLine();
      }
      rxLength = 0; discardLine = false;
    } else if (!discardLine) {
      if (c == '\0' || rxLength >= sizeof(rx) - 1) discardLine = true;
      else rx[rxLength++] = c;
    }
  }
}
