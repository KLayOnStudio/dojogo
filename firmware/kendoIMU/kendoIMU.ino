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
// Packet (26 bytes, the same layout the app already reads):
//   bytes 0-3   XIAO micros() when the IMU was read (little-endian u32)
//   bytes 4-25  BMI160 registers 0x0C-0x21, raw:
//     4-9   gyro X/Y/Z   (i16, ±2000 °/s → 16.4 counts per °/s)
//     10-15 accel X/Y/Z  (i16, ±16 g     → 2048 counts per g)
//     16-18 BMI160 sensor time (24-bit, 39.0625 µs ticks)
//     19    status, 20-23 interrupt status
//     24-25 temperature (i16)
// The app finds the accel range by itself (gravity at rest), so changing
// ACCEL_RANGE below needs no app change.
//
// LED: blinks while waiting for the phone, stays on while connected,
// flashes fast if the BMI160 isn't found (check the wiring).

#include <ArduinoBLE.h>
#include <Wire.h>

// ---------------- Settings ----------------

#define SENSOR_ROLE   "tsuba"     // "tsuba" (main) or "tsuka" (optional)

#define SAMPLE_US     5000        // 200 Hz

// Accelerometer range: 0x03 = ±2 g, 0x05 = ±4 g, 0x08 = ±8 g, 0x0C = ±16 g.
// ±2 g clips during a swing, so use ±16 g.
#define ACCEL_RANGE   0x0C

// ---------------- BMI160 ----------------

#define BMI160_ADDR   0x68        // 0x69 if the module's SDO/SA0 pin is pulled high

#define REG_CHIP_ID   0x00        // reads 0xD1 on a BMI160
#define REG_DATA      0x0C        // gyro X low byte: start of the 22-byte read
#define REG_ACC_CONF  0x40
#define REG_ACC_RANGE 0x41
#define REG_GYR_CONF  0x42
#define REG_GYR_RANGE 0x43
#define REG_CMD       0x7E

#define CMD_SOFT_RESET  0xB6
#define CMD_ACC_NORMAL  0x11
#define CMD_GYR_NORMAL  0x15

// ---------------- BLE ----------------

// Same service/characteristic the app already looks for
BLEService imuService("19B10000-E8F2-537E-4F6C-D104768A1214");
BLECharacteristic imuCharacteristic("19B10001-E8F2-537E-4F6C-D104768A1214",
                                    BLERead | BLENotify, 26, true);

String deviceName;

// --------------------------------------------------
// BMI160 helpers
// --------------------------------------------------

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

bool setupBMI160() {
  uint8_t id = 0;
  if (!readRegisters(REG_CHIP_ID, &id, 1) || id != 0xD1) return false;

  writeRegister(REG_CMD, CMD_SOFT_RESET);   // start from a known state
  delay(100);

  writeRegister(REG_CMD, CMD_ACC_NORMAL);   // accelerometer on
  delay(50);
  writeRegister(REG_CMD, CMD_GYR_NORMAL);   // gyroscope on
  delay(100);

  writeRegister(REG_ACC_CONF, 0x29);        // 200 Hz, normal filter
  writeRegister(REG_ACC_RANGE, ACCEL_RANGE);
  writeRegister(REG_GYR_CONF, 0x29);        // 200 Hz, normal filter
  writeRegister(REG_GYR_RANGE, 0x00);       // ±2000 °/s
  return true;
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
  pinMode(LED_BUILTIN, OUTPUT);
  led(false);

  Wire.begin();
  Wire.setClock(400000);                    // fast I2C: the 22-byte read takes ~0.6 ms

  if (!setupBMI160()) {
    Serial.println("BMI160 not found. Check wiring and address (0x68/0x69).");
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

  uint32_t now = micros();
  bool connected = BLE.connected();

  // LED: solid while connected, slow blink while waiting
  led(connected || (millis() / 500) % 2 == 0);

  if (!connected) return;

  // Keep an exact 200 Hz grid: step the deadline by SAMPLE_US instead of
  // restarting it from "now", so loop delays don't slow the rate down.
  // If we fall far behind (e.g. a long BLE event), skip ahead instead of bursting.
  static uint32_t nextSample = 0;
  if ((int32_t)(now - nextSample) < 0) return;
  nextSample += SAMPLE_US;
  if ((int32_t)(now - nextSample) > (int32_t)SAMPLE_US) nextSample = now + SAMPLE_US;

  uint8_t packet[26];
  if (!readRegisters(REG_DATA, packet + 4, 22)) return;

  packet[0] = now & 0xFF;
  packet[1] = (now >> 8) & 0xFF;
  packet[2] = (now >> 16) & 0xFF;
  packet[3] = (now >> 24) & 0xFF;

  imuCharacteristic.writeValue(packet, sizeof(packet));
}
