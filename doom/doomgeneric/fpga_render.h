#ifndef DOOM_FPGA_RENDER_H
#define DOOM_FPGA_RENDER_H

#include <stdint.h>

void FPGA_Init(int argc, char **argv);
int FPGA_Active(void);
void FPGA_BeginFrame(void);
void FPGA_Palette(const uint8_t *rgb);
void FPGA_Column(int x, int y, int count, uint32_t position, uint32_t step,
                 const uint8_t *source, const uint8_t *map, const uint8_t *software);
void FPGA_Span(int x, int y, int count, uint32_t position, uint32_t step,
               const uint8_t *source, const uint8_t *map, const uint8_t *software);
void FPGA_FinishFrame(const uint8_t *software);

#endif
