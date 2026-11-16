// kendoIMU.ino
// DojoGo shinai sensor: Seeed XIAO nRF52840 (Sense) + one BMI160 over I2C.
//
// ONE sketch for both controllers. Set SENSOR_ROLE below before uploading:
//   "tsuba"  the MAIN sensor (required by the app)
//   "tsuka"  the OPTIONAL second sensor, for better trajectory reconstruction
//
// The device advertises as KendoIMU_<role>_<ID>, e.g. KendoIMU_tsuba_3F2A.
// <ID> is the last 4 hex digits of this board's Bluetooth address. It never
// changes, so you can write it on a sticker. The serial monitor prints it at
// startup too.
//
// BATCHING: Bluetooth only exchanges data every ~15–30 ms and fits only a few
// messages each time, so one sample per message lost over half the samples
// (test of 2026-11-16: 86 of 200 per second arrived). The sketch now samples
// on an exact 200 Hz grid and sends BATCH samples per message.
//
// Packet (8 + 14 × n bytes, little-endian; DojoGo Sensor Protocol v1 layout):
//   u8   version = 1
//   u8   n = samples in this packet
//   u16  sequence, +1 per packet (a gap = a lost packet)
//   u32  t0 = XIAO micros() of the first sample
//   n × [ u16 dt (µs since t0) · i16 gyro x,y,z · i16 accel x,y,z ]  (raw counts)
// Gyro ±2000 °/s (16.4 counts per °/s). Accel range below; the app measures it
// from gravity by itself, so changing ACCEL_RANGE needs no app change.
//
// LED: blinks while waiting for the phone, stays on while connected,
// flashes fast if the BMI160 isn't found (check the wiring). When it isn't
// found, the Serial Monitor (115200) lists every I2C device the board can see.

#include <ArduinoBLE.h>
#include <Wire.h>

// ---------------- Settings ----------------

#define SENSOR_ROLE   "tsuba"     // "tsuba" (main) or "tsuka" (optional)

#define SAMPLE_US     5000        // 200 Hz
#define BATCH         8           // samples per message (8 → 25 messages/s, 120 bytes each)

// Accelerometer range: 0x03 = ±2 g, 0x05 = ±4 g, 0x08 = ±8 g, 0x0C = ±16 g.
// Swings reached 7.5 g in testing, so use ±16 g.
#define ACCEL_RANGE   0x0C

// ---------------- BMI160 ----------------

// The BMI160 answers at 0x68, or 0x69 if the module's SDO/SA0 pin is pulled high.
// The sketch tries both and uses whichever answers.
uint8_t bmiAddr = 0x68;

#define REG_CHIP_ID   0x00        // reads 0xD1 on a BMI160
#define REG_DATA      0x0C        // gyro X/Y/Z then accel X/Y/Z: 12 bytes
#define REG_ACC_CONF  0x40
#define REG_ACC_RANGE 0x41
#define REG_GYR_CONF  0x42
#define REG_GYR_RANGE 0x43
#define REG_CMD       0x7E

#define CMD_SOFT_RESET  0xB6
#define CMD_ACC_NORMAL  0x11
#define CMD_GYR_NORMAL  0x15

// ---------------- BLE ----------------

#define HEADER_BYTES  8
#define SAMPLE_BYTES  14
#define PACKET_MAX    (HEADER_BYTES + SAMPLE_BYTES * BATCH)

// Same service/characteristic the app already looks for
BLEService imuService("19B10000-E8F2-537E-4F6C-D104768A1214");
BLECharacteristic imuCharacteristic("19B10001-E8F2-537E-4F6C-D104768A1214",
                                    BLERead | BLENotify, PACKET_MAX, false);

String deviceName;

uint8_t packet[PACKET_MAX];
uint8_t count = 0;                // samples in the current packet
uint32_t t0 = 0;                  // micros() of its first sample
uint16_t sequence = 0;

// --------------------------------------------------
// BMI160 helpers
// --------------------------------------------------

void writeRegister(uint8_t reg, uint8_t value) {
  Wire.beginTransmission(bmiAddr);
  Wire.write(reg);
  Wire.write(value);
  Wire.endTransmission();
}

bool readRegisters(uint8_t reg, uint8_t *data, uint8_t length) {
  Wire.beginTransmission(bmiAddr);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;

  if (Wire.requestFrom(bmiAddr, length) != length) return false;
  for (uint8_t i = 0; i < length; i++) data[i] = Wire.read();
  return true;
}

// Looks for a BMI160 at 0x68 and 0x69, retrying for ~1 s (it may still be powering up).
bool findBMI160() {
  for (int attempt = 0; attempt < 10; attempt++) {
    for (uint8_t addr = 0x68; addr <= 0x69; addr++) {
      bmiAddr = addr;
      uint8_t id = 0;
      if (readRegisters(REG_CHIP_ID, &id, 1)) {
        Serial.print("Device at 0x");
        Serial.print(addr, HEX);
        Serial.print(", chip ID 0x");
        Serial.println(id, HEX);
        if (id == 0xD1) return true;
      }
    }
    delay(100);
  }
  return false;
}

// Prints every address that answers on the I2C bus (for wiring problems).
void scanI2C() {
  Serial.println("I2C scan:");
  int found = 0;
  for (uint8_t addr = 1; addr < 127; addr++) {
    Wire.beginTransmission(addr);
    if (Wire.endTransmission() == 0) {
      Serial.print("  found 0x");
      Serial.println(addr, HEX);
      found++;
    }
  }
  if (found == 0) Serial.println("  nothing. Check SDA/SCL wires and the IMU's power (3V3, GND).");
}

bool setupBMI160() {
  if (!findBMI160()) return false;
  Serial.print("BMI160 found at 0x");
  Serial.println(bmiAddr, HEX);

  writeRegister(REG_CMD, CMD_SOFT_RESET);   // start from a known state
  delay(100);

  writeRegister(REG_CMD, CMD_ACC_NORMAL);   // accelerometer on
  delay(50);
  writeRegister(REG_CMD, CMD_GYR_NORMAL);   // gyroscope on
  delay(100);

  // The IMU measures at 1600 Hz on its own clock; we read the latest value at
  // 200 Hz. A fast internal rate means each value is at most ~0.6 ms old when
  // read (at 200 Hz it could be up to 5 ms old, which blurred the two-sensor
  // timing by ~±0.8 ms). OSR4 = the IMU averages 4 measurements: less noise and
  // a ~160 Hz (accel) / ~70 Hz (gyro) low-pass, so reading at 200 Hz doesn't alias.
  writeRegister(REG_ACC_CONF, 0x0C);        // accel: 1600 Hz, OSR4 filter
  writeRegister(REG_ACC_RANGE, ACCEL_RANGE);
  writeRegister(REG_GYR_CONF, 0x0C);        // gyro: 1600 Hz, OSR4 filter
  writeRegister(REG_GYR_RANGE, 0x00);       // ±2000 °/s
  return true;
}

// --------------------------------------------------
// Packet helpers
// --------------------------------------------------

void put16(uint8_t *p, uint16_t v) { p[0] = v & 0xFF; p[1] = v >> 8; }
void put32(uint8_t *p, uint32_t v) { put16(p, v & 0xFFFF); put16(p + 2, v >> 16); }

void sendPacket() {
  if (count == 0) return;
  packet[0] = 1;                            // version
  packet[1] = count;
  put16(packet + 2, sequence++);
  put32(packet + 4, t0);
  imuCharacteristic.writeValue(packet, HEADER_BYTES + SAMPLE_BYTES * count);
  count = 0;
}

// --------------------------------------------------
// LED (the XIAO's LED is on when the pin is LOW)
// --------------------------------------------------

void led(bool on) {
  digitalWrite(LED_BUILTIN, on ? LOW : HIGH);
}

void failForever() {
  // BMI160 not found: fast flashing, nothing else runs
  while (true) {
    led(true);  delay(100);
    led(false); delay(100);
  }
}

// --------------------------------------------------
// Setup
// --------------------------------------------------

void setup() {
  Serial.begin(115200);
  delay(1500);                              // time to open the Serial Monitor after a reset
  pinMode(LED_BUILTIN, OUTPUT);
  led(false);

  Wire.begin();
  Wire.setClock(400000);                    // fast I2C: the 12-byte read takes ~0.4 ms

  delay(200);                               // let the IMU power up
  if (!setupBMI160()) {
    Serial.println("BMI160 not found (expected chip ID 0xD1 at 0x68 or 0x69).");
    scanI2C();
    failForever();
  }

  if (!BLE.begin()) {
    Serial.println("BLE failed to start.");
    failForever();
  }

  // Name: KendoIMU_<role>_<last 4 hex digits of the Bluetooth address>
  String id = BLE.address();                // "xx:xx:xx:xx:3f:2a"
  id = id.substring(12);                    // "3f:2a"
  id.replace(":", "");
  id.toUpperCase();                         // "3F2A"
  deviceName = String("KendoIMU_") + SENSOR_ROLE + "_" + id;

  BLE.setLocalName(deviceName.c_str());
  BLE.setDeviceName(deviceName.c_str());
  // Ask the phone for a 15–30 ms exchange interval (units of 1.25 ms). iOS decides.
  BLE.setConnectionInterval(12, 24);
  BLE.setAdvertisedService(imuService);
  imuService.addCharacteristic(imuCharacteristic);
  BLE.addService(imuService);
  BLE.advertise();

  Serial.print("Advertising as ");
  Serial.println(deviceName);
}

// --------------------------------------------------
// Main loop
// --------------------------------------------------

void loop() {
  BLE.poll();

  bool connected = BLE.connected();

  // LED: solid while connected, slow blink while waiting
  led(connected || (millis() / 500) % 2 == 0);

  static bool wasConnected = false;
  static uint32_t nextSample = 0;
  if (!connected) {
    wasConnected = false;
    return;
  }
  if (!wasConnected) {
    // Fresh start for each connection
    wasConnected = true;
    count = 0;
    nextSample = micros();
  }

  // Exact 200 Hz grid: step the deadline by SAMPLE_US instead of restarting it
  // from "now". Each sample keeps its real read time, so a late sample is still
  // timed correctly. After a long stall, skip ahead instead of bursting.
  uint32_t now = micros();
  if ((int32_t)(now - nextSample) < 0) return;
  nextSample += SAMPLE_US;
  if ((int32_t)(now - nextSample) > (int32_t)(4 * SAMPLE_US)) nextSample = now + SAMPLE_US;

  uint8_t imu[12];
  if (!readRegisters(REG_DATA, imu, 12)) return;

  // dt is 16-bit (max 65 ms): send early if a stall pushed this sample too far from t0
  if (count > 0 && (now - t0) > 60000) sendPacket();
  if (count == 0) t0 = now;

  uint8_t *s = packet + HEADER_BYTES + SAMPLE_BYTES * count;
  put16(s, (uint16_t)(now - t0));
  memcpy(s + 2, imu, 12);                   // gyro x,y,z then accel x,y,z, as the BMI160 stores them
  count++;

  if (count == BATCH) sendPacket();
}
