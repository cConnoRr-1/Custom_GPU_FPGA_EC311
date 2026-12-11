#include "doomgeneric.h"
#include "fpga_render.h"

static uint32_t ticks;

void DG_Init(void) {}
void DG_DrawFrame(void) { ticks += 30; }
void DG_SleepMs(uint32_t ms) { ticks += ms; }
uint32_t DG_GetTicksMs(void) { return ticks++; }
int DG_GetKey(int *pressed, unsigned char *key) { (void)pressed; (void)key; return 0; }
void DG_SetWindowTitle(const char *title) { (void)title; }

int main(int argc, char **argv)
{
    FPGA_Init(argc, argv);
    if (!FPGA_Active())
        return 2;
    doomgeneric_Create(argc, argv);
    for (;;)
        doomgeneric_Tick();
}
