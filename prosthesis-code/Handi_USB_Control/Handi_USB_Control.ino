// Control USB de banco. Sin Bluetooth/HTTP. No habilita motores al arrancar.
#include <Wire.h>
#include <Adafruit_MotorShield.h>
#include "ESP32Encoder.h"

Adafruit_MotorShield shield1(0x60), shield2(0x61);
Adafruit_DCMotor* motors[5];
ESP32Encoder encoders[5];
const int pinA[5]={27,25,16,18,5}, pinB[5]={14,26,17,19,23};
const int bits[5]={0,1,2,3,5};
const long maximum[6]={600,550,600,550,130,400};
const unsigned long COMMAND_TIMEOUT_MS=700, STALL_MS=1500;
const int PWM_LIMIT=40, POSITION_TOLERANCE=3;
const uint8_t positiveDrive[5]={BACKWARD,FORWARD,FORWARD,FORWARD,BACKWARD};
// Referencia del codigo Web. Validar cableado/sentido en el banco por eje.
bool shieldsOk=false, armed=false, calibrated=false, moving=false;
uint8_t selected=0;
long targets[5]={0}, previous[5]={0};
unsigned long lastProgress[5]={0}, lastControl=0, lastTelemetry=0;
const char* fault="";
char buffer[96]; size_t used=0; bool discard=false;
unsigned long lastByte=0;

void halt() {
  armed=false;
  moving=false;
  for(int i=0;i<5;i++) {
    if(motors[i]) { motors[i]->setSpeed(0); motors[i]->run(RELEASE); }
    targets[i]=(long)encoders[i].getCount();
  }
  pinMode(13,OUTPUT); digitalWrite(13,LOW); // E sin feedback: sin PWM de servo.
}

void fail(const char* reason) { fault=reason; halt(); }

void report(unsigned long id,const char* command,bool ok,const char* error) {
  Serial.print("{\"protocol\":\"HANDI_USB_CONTROL_V1\",\"id\":"); Serial.print(id);
  Serial.print(",\"command\":\""); Serial.print(command);
  Serial.print("\",\"ok\":"); Serial.print(ok?"true":"false");
  Serial.print(",\"error\":\""); Serial.print(error);
  Serial.print("\",\"fault\":\""); Serial.print(fault);
  Serial.print("\",\"armed\":"); Serial.print(armed?"true":"false");
  Serial.print(",\"calibrated\":"); Serial.print(calibrated?"true":"false");
  Serial.print(",\"shields_ok\":"); Serial.print(shieldsOk?"true":"false");
  Serial.print(",\"mask\":"); Serial.print(selected);
  Serial.print(",\"uptime_ms\":"); Serial.print(millis());
  Serial.print(",\"positions\":{");
  const char* keys[5]={"A","B","C","D","F"};
  for(int i=0;i<5;i++) {
    if(i) Serial.print(',');
    Serial.print('"'); Serial.print(keys[i]); Serial.print("\":");
    char value[24]; snprintf(value,sizeof(value),"%lld",(long long)encoders[i].getCount());
    Serial.print(value);
  }
  Serial.print(",\"E\":0},\"encoder_available\":{\"A\":true,\"B\":true,\"C\":true,\"D\":true,\"E\":false,\"F\":true},\"limits\":{");
  for(int i=0;i<6;i++) {
    if(i) Serial.print(',');
    Serial.print('"'); Serial.print((char)('A'+i));
    Serial.print("\":{\"min\":0,\"max\":"); Serial.print(maximum[i]); Serial.print('}');
  }
  Serial.println("}}");
}

bool unsignedNumber(const char* text,unsigned long& value) {
  if(!*text) return false;
  value=0;
  for(const char* p=text;*p;p++) {
    if(*p<'0'||*p>'9'||value>100000UL) return false;
    value=value*10+(*p-'0');
  }
  return value<=1000000UL;
}

void process() {
  buffer[used]='\0';
  char* idText=strchr(buffer,' ');
  if(!idText) { fail("INVALID_FRAME"); report(0,"INVALID",false,fault); return; }
  *idText++='\0';
  char* argument=strchr(idText,' ');
  if(argument) *argument++='\0';
  unsigned long id;
  if(!unsignedNumber(idText,id)||!id) { fail("INVALID_ID"); report(0,"INVALID",false,fault); return; }
  const char* command=buffer; const char* error="";
  if(!strcmp(command,"STATUS")&&!argument) { /* consulta no renueva plazo */ }
  else if(!strcmp(command,"DISARM")&&!argument) { halt(); }
  else if(!strcmp(command,"S")&&!argument) {
    bool wasArmed=armed; halt(); armed=wasArmed; lastControl=millis();
  } else if(!strcmp(command,"MASK")&&argument) {
    unsigned long mask;
    if(!unsignedNumber(argument,mask)||mask>63||(mask&16)) error="INVALID_MASK_E_DISABLED";
    else { halt(); selected=(uint8_t)mask; }
  } else if(!strcmp(command,"ZERO")&&!argument) {
    if(armed||selected) error="DISARM_AND_CLEAR_MASK_FIRST";
    else {
      halt();
      for(int i=0;i<5;i++) { encoders[i].clearCount(); targets[i]=0; }
      calibrated=true; fault=""; // Confirmacion humana de referencia abierta, NO homing.
    }
  } else if(!strcmp(command,"CLEAR")&&!argument) {
    if(armed||selected||!shieldsOk) error="DISARM_AND_CLEAR_MASK_FIRST";
    else fault=""; // Solo reconocimiento explicito, sin cambiar encoders.
  } else if(!strcmp(command,"ARM")&&!argument) {
    if(!shieldsOk||!calibrated||!selected||*fault) error="NOT_READY";
    else {
      halt(); bool valid=true;
      for(int i=0;i<5;i++) {
        long long count=encoders[i].getCount();
        if((selected&(1<<bits[i]))&&(count<0||count>maximum[bits[i]])) valid=false;
        previous[i]=(long)count; lastProgress[i]=millis();
      }
      if(!valid) error="POSITION_OUT_OF_RANGE";
      else { armed=true; lastControl=millis(); }
    }
  } else if(!strcmp(command,"MOVE")&&argument) {
    long requested[6]; int consumed=0;
    int count=sscanf(argument,"A%ld,B%ld,C%ld,D%ld,E%ld,F%ld%n",
      &requested[0],&requested[1],&requested[2],&requested[3],&requested[4],&requested[5],&consumed);
    bool valid=count==6&&consumed==(int)strlen(argument);
    if(valid) for(int i=0;i<6;i++) if(requested[i]<0||requested[i]>maximum[i]) valid=false;
    if(!valid) error="TARGET_OUT_OF_RANGE_OR_INVALID";
    else if(!armed) error="NOT_ARMED";
    else {
      for(int i=0;i<5;i++) if(selected&(1<<bits[i])) targets[i]=requested[bits[i]];
      moving=true;
      lastControl=millis();
    }
  } else error="UNKNOWN_COMMAND";
  if(*error) fail(error);
  report(id,command,!*error,error);
}

void setup() {
  pinMode(13,OUTPUT); digitalWrite(13,LOW);
  Serial.begin(115200); Wire.begin(); Wire.setTimeOut(50);
  bool first=shield1.begin(), second=shield2.begin(); shieldsOk=first&&second;
  motors[0]=shield1.getMotor(1); motors[1]=shield2.getMotor(2);
  motors[2]=shield2.getMotor(3); motors[3]=shield1.getMotor(2); motors[4]=shield2.getMotor(1);
  halt();
  ESP32Encoder::useInternalWeakPullResistors=puType::up;
  for(int i=0;i<5;i++) { encoders[i].attachSingleEdge(pinA[i],pinB[i]); encoders[i].clearCount(); }
  if(!shieldsOk) fault="SHIELD_NOT_FOUND";
}

void loop() {
  unsigned long now=millis();
  if(armed&&now-lastControl>COMMAND_TIMEOUT_MS) fail("COMMAND_TIMEOUT");
  if((used||discard)&&now-lastByte>250) { used=0; discard=true; }
  int budget=128;
  while(Serial.available()&&budget-->0) {
    char ch=(char)Serial.read(); lastByte=millis();
    if(ch=='\n') {
      if(discard) { fail("INVALID_FRAME"); report(0,"INVALID",false,fault); }
      else { if(used&&buffer[used-1]=='\r') used--; process(); }
      used=0; discard=false;
    } else if(!discard) {
      if(ch=='\0'||used>=sizeof(buffer)-1) { used=0; discard=true; }
      else buffer[used++]=ch;
    }
  }
  // Verificar TODOS los ejes activos antes de actuar en cualquiera.
  long counts[5];
  for(int i=0;i<5;i++) {
    long long value=encoders[i].getCount();
    if(armed&&(selected&(1<<bits[i]))&&(value<0||value>maximum[bits[i]])) fail("ENCODER_LIMIT");
    counts[i]=(long)value;
    if(armed&&moving&&(selected&(1<<bits[i]))) {
      long step=counts[i]-previous[i], remaining=targets[i]-previous[i];
      if((remaining>POSITION_TOLERANCE&&step<-2)||
         (remaining<-POSITION_TOLERANCE&&step>2)) fail("ENCODER_DIRECTION");
    }
    if(counts[i]!=previous[i]) { previous[i]=counts[i]; lastProgress[i]=now; }
    if(abs(targets[i]-counts[i])<=POSITION_TOLERANCE) lastProgress[i]=now;
    if(armed&&moving&&(selected&(1<<bits[i]))&&now-lastProgress[i]>STALL_MS) fail("NO_PROGRESS");
  }
  static unsigned long lastUpdate=0;
  if(now-lastUpdate>=20) {
    lastUpdate=now;
    for(int i=0;i<5;i++) {
      if(!armed||!moving||!(selected&(1<<bits[i]))) {
        motors[i]->setSpeed(0); motors[i]->run(RELEASE); continue;
      }
      long error=targets[i]-counts[i];
      if(abs(error)<=POSITION_TOLERANCE) { motors[i]->setSpeed(0); motors[i]->run(RELEASE); }
      else {
        int pwm=min(PWM_LIMIT,max(18,(int)(abs(error)/2)));
        motors[i]->setSpeed(pwm);
        // Sentido heredado del firmware original; verificar en banco.
        motors[i]->run(error>0?positiveDrive[i]:(positiveDrive[i]==FORWARD?BACKWARD:FORWARD));
      }
    }
  }
  if(now-lastTelemetry>=100) { lastTelemetry=now; report(0,"TELEMETRY",true,""); }
}
