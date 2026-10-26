// dojogo-sensor.ino
// DojoGo shinai sensor — Seeed XIAO nRF52840 Sense + GY-BMI160 (I2C)
//
// Streams gyro + accel at 200 Hz over BLE, batched 8 samples per notification.
// Wire format: DojoGo Sensor Protocol v1 (docs/SHINAI_SENSOR_PLAN.md).
//
// Board: "Seeed XIAO BLE Sense - nRF52840" (Seeed nRF mbed-enabled Boards)
// Library: ArduinoBLE
// Wiring: BMI160 SDA → D4, SCL → D5, VCC → 3V3, GND → GND (SDO low → address 0x68)

#include <ArduinoBLE.h>
#include <Wire.h>

// --------------------------------------------------
// Protocol / firmware
// --------------------------------------------------

static const uint8_t PROTOCOL_VERSION = 1;
static const uint8_t FW_MAJOR = 1;
static const uint8_t FW_MINOR = 0;
static const uint8_t SENSOR_BMI160 = 1;

static const uint16_t SAMPLE_HZ = 200;
static const uint32_t SAMPLE_US = 1000000UL / SAMPLE_HZ;
static const uint8_t MAX_BATCH = 8;            // 8 + 14·8 = 120 bytes per notification
static const uint8_t HEADER_BYTES = 8;
static const uint8_t SAMPLE_BYTES = 14;

static const uint16_t ACC_COUNTS_PER_G = 2048;      // ±16 g
static const uint16_t GYR_COUNTS_PER_DPS_X10 = 164; // ±2000 °/s = 16.4 counts per °/s

// --------------------------------------------------
// BMI160
// --------------------------------------------------

static const uint8_t BMI160_ADDR = 0x68;   // 0x69 if SDO is tied high
static const uint8_t REG_CHIP_ID = 0x00;   // reads 0xD1
static const uint8_t REG_DATA_GYR = 0x0C;  // gyro x,y,z then accel x,y,z (12 bytes)
static const uint8_t REG_ACC_CONF = 0x40;
static const uint8_t REG_ACC_RANGE = 0x41;
static const uint8_t REG_GYR_CONF = 0x42;
static const uint8_t REG_GYR_RANGE = 0x43;
static const uint8_t REG_CMD = 0x7E;

// --------------------------------------------------
// BLE
// --------------------------------------------------

BLEService sensorService("B73A0001-AC3E-4731-A8D2-1C823A687F0B");
BLECharacteristic dataChar("B73A0002-AC3E-4731-A8D2-1C823A687F0B",
                           BLENotify, HEADER_BYTES + SAMPLE_BYTES * MAX_BATCH, false);
BLECharacteristic infoChar("B73A0003-AC3E-4731-A8D2-1C823A687F0B", BLERead, 12, true);
BLECharacteristic controlChar("B73A0004-AC3E-4731-A8D2-1C823A687F0B",
                              BLEWrite | BLEWriteWithoutResponse, 4, false);

// --------------------------------------------------
// State
// --------------------------------------------------

static bool imuOK = false;
static uint8_t batchSize = MAX_BATCH;
static uint8_t packet[HEADER_BYTES + SAMPLE_BYTES * MAX_BATCH];
static uint8_t count = 0;
static uint16_t seq = 0;
static uint32_t t0 = 0;
static uint32_t nextSample = 0;

static inline void put16(uint8_t *p, uint16_t v) { p[0] = v & 0xFF; p[1] = v >> 8; }
static inline void put32(uint8_t *p, uint32_t v) {
  p[0] = v & 0xFF; p[1] = (v >> 8) & 0xFF; p[2] = (v >> 16) & 0xFF; p[3] = v >> 24;
}

void writeRegister(uint8_t reg, uint8_t value) {
  Wire.beginTransmission(BMI160_ADDR);
  Wire.write(reg);
  Wire.write(value);
  Wire.endTransmission();
}

bool readRegisters(uint8_t reg, uint8_t *data, uint8_t length) {
  Wire.beginTransmission(BMI160_ADDR);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom(BMI160_ADDR, length) != length) return false;
  for (uint8_t i = 0; i < length; i++) data[i] = Wire.read();
  return true;
}

bool setupIMU() {
  uint8_t id = 0;
  if (!readRegisters(REG_CHIP_ID, &id, 1) || id != 0xD1) return false;

  writeRegister(REG_CMD, 0x11);      // accel → normal mode
  delay(50);
  writeRegister(REG_CMD, 0x15);      // gyro → normal mode
  delay(100);

  // Output data rate 400 Hz (we sample at 200 Hz, so every read is fresh)
  writeRegister(REG_ACC_CONF, 0x2A);
  writeRegister(REG_GYR_CONF, 0x2A);
  writeRegister(REG_ACC_RANGE, 0x0C);  // ±16 g — a swing blows past ±2 g
  writeRegister(REG_GYR_RANGE, 0x00);  // ±2000 °/s
  return true;
}

void writeInfo() {
  uint8_t info[12];
  info[0] = PROTOCOL_VERSION;
  info[1] = SENSOR_BMI160;
  put16(info + 2, SAMPLE_HZ);
  info[4] = batchSize;
  info[5] = imuOK ? 0x01 : 0x00;
  put16(info + 6, ACC_COUNTS_PER_G);
  put16(info + 8, GYR_COUNTS_PER_DPS_X10);
  info[10] = FW_MAJOR;
  info[11] = FW_MINOR;
  infoChar.writeValue(info, sizeof(info));
}

void onControlWritten(BLEDevice, BLECharacteristic) {
  uint8_t cmd[4] = {0};
  int n = controlChar.valueLength();
  controlChar.readValue(cmd, min(n, 4));
  if (n >= 2 && cmd[0] == 0x01 && cmd[1] >= 1 && cmd[1] <= MAX_BATCH) {
    batchSize = cmd[1];
    count = 0;
    writeInfo();
  }
}

// --------------------------------------------------
// Setup
// --------------------------------------------------

void setup() {
  pinMode(LED_BUILTIN, OUTPUT);
  digitalWrite(LED_BUILTIN, HIGH);   // XIAO LEDs are active low: HIGH = off

  Wire.begin();
  Wire.setClock(400000);             // 12-byte read in ~0.4 ms instead of ~2.5 ms

  imuOK = setupIMU();

  if (!BLE.begin()) {
    while (1) {                      // fast blink: BLE failed
      digitalWrite(LED_BUILTIN, !digitalRead(LED_BUILTIN));
      delay(100);
    }
  }

  BLE.setLocalName("DojoGo Sensor");
  BLE.setDeviceName("DojoGo Sensor");
  BLE.setConnectionInterval(6, 12);  // 7.5–15 ms; iOS settles on 15 ms

  sensorService.addCharacteristic(dataChar);
  sensorService.addCharacteristic(infoChar);
  sensorService.addCharacteristic(controlChar);
  BLE.addService(sensorService);
  BLE.setAdvertisedService(sensorService);

  controlChar.setEventHandler(BLEWritten, onControlWritten);
  writeInfo();

  BLE.advertise();
}

// --------------------------------------------------
// Loop
// --------------------------------------------------

void loop() {
  BLE.poll();

  // LED: slow blink while advertising, solid while connected, off if no IMU
  bool connected = BLE.connected();
  if (!imuOK) {
    digitalWrite(LED_BUILTIN, HIGH);
  } else if (connected) {
    digitalWrite(LED_BUILTIN, LOW);
  } else {
    digitalWrite(LED_BUILTIN, (millis() / 500) % 2 ? LOW : HIGH);
  }

  if (!imuOK || !dataChar.subscribed()) {
    count = 0;
    return;
  }

  uint32_t now = micros();
  if ((int32_t)(now - nextSample) < 0) return;
  nextSample += SAMPLE_US;
  if ((int32_t)(now - nextSample) > (int32_t)(SAMPLE_US * 4)) {
    nextSample = now + SAMPLE_US;    // fell far behind (BLE stall): resync, don't burst
  }

  uint8_t raw[12];
  if (!readRegisters(REG_DATA_GYR, raw, sizeof(raw))) return;

  if (count == 0) t0 = now;
  uint8_t *s = packet + HEADER_BYTES + SAMPLE_BYTES * count;
  put16(s, (uint16_t)(now - t0));
  memcpy(s + 2, raw, 12);            // BMI160 order already: gx gy gz ax ay az, LE int16

  if (++count >= batchSize) {
    packet[0] = PROTOCOL_VERSION;
    packet[1] = count;
    put16(packet + 2, seq);
    put32(packet + 4, t0);
    dataChar.writeValue(packet, HEADER_BYTES + SAMPLE_BYTES * count);
    seq++;                           // increments even if the stack drops it → app sees the gap
    count = 0;
  }
}
