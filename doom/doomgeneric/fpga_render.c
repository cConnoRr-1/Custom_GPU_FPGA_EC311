// Doomgeneric Nexys A7 backend. Engine/platform integration is GPL-2.0.
#include "fpga_render.h"
#include "i_system.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif

enum { MAX_PIXELS = 320 * 240, COLUMN_SLOTS = 1024, COLUMN_BYTES = 0x6000, FLAT_SLOTS = 8, LIGHT_SLOTS = 32 };
enum { UPLOAD = 1, PALETTE, COLUMN, SPAN, LITERAL, PRESENT };
static uint8_t columns[COLUMN_BYTES], flats[FLAT_SLOTS][4096], lights[LIGHT_SLOTS][256];
static const uint8_t *flat_key[FLAT_SLOTS], *light_key[LIGHT_SLOTS];
struct column_cache {
    const uint8_t *source;
    unsigned low, high, address;
};
static struct column_cache column_entries[COLUMN_SLOTS];
static unsigned column_cursor;
static unsigned next_column, next_flat, next_light;
static uint8_t expected[2][MAX_PIXELS], known[MAX_PIXELS], palette[512], bank_palette[2][512];
static int active, half, width, top, pixels, back, valid[2];
static unsigned frame_number, frame_limit, draw_count, literal_count;
static const char *capture_dir;
static uint8_t *commands;
static size_t used, allocated;
#ifdef _WIN32
static HANDLE port = INVALID_HANDLE_VALUE;

static void send_bytes(const uint8_t *bytes, size_t count)
{
    while (count > 0) {
        DWORD sent = 0;
        DWORD chunk = count > 16384 ? 16384 : (DWORD)count;
        if (!WriteFile(port, bytes, chunk, &sent, NULL) || sent == 0)
            I_Error("FPGA serial write failed (%lu). Reset the board before reconnecting.", (unsigned long)GetLastError());
        bytes += sent;
        count -= sent;
    }
}

static uint8_t receive_byte(void)
{
    uint8_t byte;
    DWORD got = 0;
    if (!ReadFile(port, &byte, 1, &got, NULL) || got != 1)
        I_Error("No FPGA response. Check the COM port and Doom bitstream, then press CPU RESET.");
    return byte;
}

static void open_port(const char *name, unsigned baud)
{
    char path[64];
    DCB settings = {0};
    COMMTIMEOUTS timeout = {0};
    if (snprintf(path, sizeof(path), "\\\\.\\%s", name) >= (int)sizeof(path))
        I_Error("Invalid COM port name.");
    port = CreateFileA(path, GENERIC_READ | GENERIC_WRITE, 0, NULL, OPEN_EXISTING, 0, NULL);
    if (port == INVALID_HANDLE_VALUE)
        I_Error("Cannot open %s (%lu). Close Drone Range and any serial terminal.", name, (unsigned long)GetLastError());
    settings.DCBlength = sizeof(settings);
    settings.BaudRate = baud;
    settings.fBinary = TRUE;
    settings.ByteSize = 8;
    settings.Parity = NOPARITY;
    settings.StopBits = ONESTOPBIT;
    timeout.ReadTotalTimeoutConstant = 3000;
    timeout.WriteTotalTimeoutConstant = 3000;
    if (!SetCommState(port, &settings) || !SetCommTimeouts(port, &timeout) ||
        !PurgeComm(port, PURGE_RXCLEAR | PURGE_TXCLEAR))
        I_Error("Unable to configure %s for %u baud, 8N1.", name, baud);
    {
        const uint8_t enter = 0xd0;
        uint8_t reply;
        send_bytes(&enter, 1);
        reply = receive_byte();
        if (reply != 0xb0 && reply != 0xb1)
            I_Error("Unexpected FPGA handshake 0x%02x. Press CPU RESET and retry.", reply);
        half = reply == 0xb0;
        printf("FPGA renderer on %s at %s. Use the Windows control window for keys.\n",
               name, half ? "160x120" : "320x240");
    }
}
#endif

static const char *argument(int argc, char **argv, const char *name)
{
    for (int i = 1; i < argc; ++i)
        if (strcmp(argv[i], name) == 0) {
            if (i + 1 == argc)
                I_Error("%s needs a value.", name);
            return argv[i + 1];
        }
    return NULL;
}

void FPGA_Init(int argc, char **argv)
{
    const char *name = argument(argc, argv, "-fpga");
    capture_dir = argument(argc, argv, "-fpgacapture");
    if (name && capture_dir)
        I_Error("Choose live FPGA or capture mode.");
    if (name) {
#ifdef _WIN32
        const char *baud = argument(argc, argv, "-fpgabaud");
        if (baud && strcmp(baud, "6000000") && strcmp(baud, "2000000"))
            I_Error("Use -fpgabaud 6000000 or -fpgabaud 2000000.");
        open_port(name, baud ? (unsigned)atoi(baud) : 6000000);
#else
        I_Error("This build supports FPGA capture files. Use the Windows build for COM.");
#endif
    } else if (capture_dir) {
        const char *size = argument(argc, argv, "-fpgaresolution");
        const char *limit = argument(argc, argv, "-fpgaframes");
        if (!size || (strcmp(size, "160") && strcmp(size, "320")))
            I_Error("Use -fpgaresolution 160 or -fpgaresolution 320.");
        half = strcmp(size, "160") == 0;
        frame_limit = limit ? (unsigned)atoi(limit) : 4;
        if (!frame_limit)
            I_Error("Capture must include at least one frame.");
    } else {
        return;
    }
    width = 320 >> half;
    top = 20 >> half;
    pixels = width * (240 >> half);
    active = 1;
}

int FPGA_Active(void) { return active; }

static void append(const void *bytes, size_t count)
{
    if (count > allocated - used) {
        const size_t new_size = (used + count) * 2 + 4096;
        uint8_t *new_commands = realloc(commands, new_size);
        if (!new_commands)
            I_Error("Out of memory building FPGA draw commands.");
        commands = new_commands;
        allocated = new_size;
    }
    memcpy(commands + used, bytes, count);
    used += count;
}

static void u8(uint8_t value) { append(&value, 1); }
static void u16(unsigned value) { u8(value); u8(value >> 8); }
static void u24(unsigned value) { u16(value); u8(value >> 16); }
static void u32(uint32_t value) { u16(value); u16(value >> 16); }

static void upload(unsigned address, unsigned size, const uint8_t *data)
{
    u8(UPLOAD);
    u16(address);
    u16(size);
    append(data, size);
}

static unsigned cache_column(const uint8_t *source, unsigned lo, unsigned hi)
{
    const unsigned count = hi - lo + 1;
    for (unsigned slot = 0; slot < COLUMN_SLOTS; ++slot) {
        const struct column_cache *entry = &column_entries[slot];
        if (entry->source == source && entry->low <= lo && entry->high >= hi &&
            !memcmp(columns + entry->address + lo - entry->low, source + lo, count))
            return (uint16_t)(entry->address - entry->low);
    }
    if (column_cursor + count > COLUMN_BYTES)
        column_cursor = 0;
    for (unsigned slot = 0; slot < COLUMN_SLOTS; ++slot) {
        struct column_cache *entry = &column_entries[slot];
        if (entry->source && column_cursor < entry->address + entry->high - entry->low + 1 &&
            entry->address < column_cursor + count)
            entry->source = NULL;
    }
    const unsigned address = column_cursor;
    column_entries[next_column] = (struct column_cache){source, lo, hi, address};
    next_column = (next_column + 1) % COLUMN_SLOTS;
    column_cursor += count;
    memcpy(columns + address, source + lo, count);
    upload(address, count, source + lo);
    return (uint16_t)(address - lo);
}

static unsigned cache_flat(const uint8_t *source)
{
    for (unsigned slot = 0; slot < FLAT_SLOTS; ++slot)
        if (flat_key[slot] == source && !memcmp(flats[slot], source, 4096))
            return 0x6000 + slot * 4096;
    const unsigned slot = next_flat;
    next_flat = (slot + 1) % FLAT_SLOTS;
    flat_key[slot] = source;
    memcpy(flats[slot], source, 4096);
    upload(0x6000 + slot * 4096, 4096, source);
    return 0x6000 + slot * 4096;
}

static unsigned cache_light(const uint8_t *map)
{
    for (unsigned slot = 0; slot < LIGHT_SLOTS; ++slot)
        if (light_key[slot] == map && !memcmp(lights[slot], map, 256))
            return 0xe0 + slot;
    const unsigned slot = next_light;
    next_light = (slot + 1) % LIGHT_SLOTS;
    light_key[slot] = map;
    memcpy(lights[slot], map, 256);
    upload((0xe0 + slot) * 256, 256, map);
    return 0xe0 + slot;
}

void FPGA_BeginFrame(void)
{
    if (!active)
        return;
    used = 0;
    draw_count = 0;
    literal_count = 0;
    memset(known, valid[back], pixels);
}

static void draw(unsigned opcode, unsigned destination, unsigned count,
                 unsigned texture, unsigned light, uint32_t position, uint32_t step)
{
    u8(opcode);
    u24(destination);
    u16(count);
    u16(texture);
    u8(light);
    u32(position);
    u32(step);
    ++draw_count;
}

void FPGA_Column(int x, int y, int count, uint32_t position, uint32_t step,
                 const uint8_t *source, const uint8_t *map, const uint8_t *software)
{
    if (!active || (half && (x & 1)) || count <= 0)
        return;
    if (half && (y & 1)) {
        ++y;
        --count;
        position += step;
        software += 320;
    }
    count = (count + half) >> half;
    if (!count)
        return;
    step <<= half;
    const unsigned address = ((y >> half) + top) * width + (x >> half);
    unsigned lo = 127, hi = 0;
    uint32_t sample = position;
    for (int i = 0; i < count; ++i) {
        unsigned index = (sample >> 16) & 127;
        if (index < lo) lo = index;
        if (index > hi) hi = index;
        sample += step;
        known[address + i * width] = 1;
        expected[back][address + i * width] = software[i * (320 << half)];
    }
    const unsigned texture = cache_column(source, lo, hi);
    draw(COLUMN, address, count, texture, cache_light(map), position, step);
}

void FPGA_Span(int x, int y, int count, uint32_t position, uint32_t step,
               const uint8_t *source, const uint8_t *map, const uint8_t *software)
{
    if (!active || (half && (y & 1)) || count <= 0)
        return;
    if (half && (x & 1)) {
        ++x;
        --count;
        position += step;
        ++software;
    }
    count = (count + half) >> half;
    if (!count)
        return;
    step <<= half;
    const unsigned address = ((y >> half) + top) * width + (x >> half);
    for (int i = 0; i < count; ++i) {
        known[address + i] = 1;
        expected[back][address + i] = software[i << half];
    }
    const unsigned texture = cache_flat(source);
    draw(SPAN, address, count, texture, cache_light(map), position, step);
}

void FPGA_Palette(const uint8_t *rgb)
{
    for (unsigned i = 0; i < 256; ++i) {
        unsigned color = ((rgb[3*i] >> 3) << 11) |
                         ((rgb[3*i+1] >> 2) << 5) | (rgb[3*i+2] >> 3);
        palette[2*i] = color;
        palette[2*i+1] = color >> 8;
    }
}

static void capture(const char *extension, const void *bytes, size_t size)
{
    char path[1024];
    if (snprintf(path, sizeof(path), "%s/frame%04u.%s", capture_dir, frame_number, extension) >= (int)sizeof(path))
        I_Error("Capture filename too long.");
    FILE *file = fopen(path, "wb");
    if (!file)
        I_Error("Cannot create %s.", path);
    size_t written = fwrite(bytes, 1, size, file);
    if (fclose(file) || written != size)
        I_Error("Cannot write %s.", path);
}

void FPGA_FinishFrame(const uint8_t *software)
{
    static uint8_t actual[MAX_PIXELS];
    memset(actual, 0, pixels);
    for (int y = 0; y < (200 >> half); ++y)
        for (int x = 0; x < width; ++x)
            actual[(y + top) * width + x] = software[(y << half) * 320 + (x << half)];
    if (!valid[back] || memcmp(bank_palette[back], palette, sizeof(palette))) {
        u8(PALETTE);
        append(palette, sizeof(palette));
        memcpy(bank_palette[back], palette, sizeof(palette));
    }
    // Menus, status bar, automap, and fuzz can modify the software shadow.
    // Send the pixels these effects changed after all ordered 3D commands.
    for (int start = 0; start < pixels;) {
        if (known[start] && expected[back][start] == actual[start]) {
            ++start;
            continue;
        }
        int end = start + 1;
        while (end < pixels && end - start < 65535 &&
               (!known[end] || expected[back][end] != actual[end]))
            ++end;
        u8(LITERAL);
        u24(start);
        u16(end - start);
        append(actual + start, end - start);
        literal_count += end - start;
        start = end;
    }
    u8(PRESENT);
    if (capture_dir) {
        capture("cmd", commands, used);
        capture("idx", actual, pixels);
        capture("pal", palette, sizeof(palette));
        printf("Frame %u: %u textured draws, %u literal pixels, %zu serial bytes\n",
               frame_number, draw_count, literal_count, used);
    }
#ifdef _WIN32
    else {
        send_bytes(commands, used);
        if (receive_byte() != 0xb2)
            I_Error("FPGA rejected the frame. Press CPU RESET and restart.");
    }
#endif
    memcpy(expected[back], actual, pixels);
    valid[back] = 1;
    back ^= 1;
    ++frame_number;
    // Clear the journal here as well for any engine paths that present twice.
    FPGA_BeginFrame();
    if (capture_dir && frame_number == frame_limit)
        exit(0);
}
