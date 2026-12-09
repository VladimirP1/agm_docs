#ifndef __DMAC_H__
#define __DMAC_H__

#include "SCM3.h"

/*
 * Description:
 * Burst Transfer Size
 * 
 */
typedef enum DMA_xBurstSize
{
    DMA_BURST_1       = 0,                              /* 1   transfer  per burst */
    DMA_BURST_4       = 1,                              /* 4   transfers per burst */
    DMA_BURST_8       = 2,                              /* 8   transfers per burst */
    DMA_BURST_16      = 3,                              /* 16  transfers per burst */
    DMA_BURST_32      = 4,                              /* 32  transfers per burst */
    DMA_BURST_64      = 5,                              /* 64  transfers per burst */
    DMA_BURST_128     = 6,                              /* 128 transfers per burst */
	DMA_BURST_256     = 7
} DMA_eBurstSize;

/*
 * Description:
 * Transfer Width
 *
 * Implementation:
 * Do not specify a greater width than actual width of the AHB bus(es)
 * The DMA driver will reject such requests, or attempts to configure
 * an internal peripheral or virtual memory block with an invalid width.
 * 
 */
typedef enum DMA_xWidth
{
    DMA_WIDTH_8_BIT       = 0,    /* 8 Bits per transfer */
    DMA_WIDTH_16_BIT      = 1,    /* 16 Bits per transfer */
    DMA_WIDTH_32_BIT      = 2,    /* 32 Bits per transfer */
    DMA_WIDTH_64_BIT      = 3,    /* 64 Bits per transfer */
    DMA_WIDTH_128_BIT     = 4,    /* 128 Bits per transfer */
    DMA_WIDTH_256_BIT     = 5,    /* 256 Bits per transfer */
    DMA_WIDTH_512_BIT     = 6,    /* 512 Bits per transfer */
    DMA_WIDTH_1024_BIT    = 7     /* 1024 Bits per transfer */

} DMA_eWidth;

/*
 * Description:
 * Enum of possible DMA flow directions & flow controllers
 *
 * Implementation:
 * Each DMA transfer operation must indicate the types of source and destination
 * (memory or peripheral), and when a peripheral is involved, whether it or the
 * DMA controller is controlling the flow.
 */
typedef enum DMA_xFlowControl
{
    DMA_MEM_TO_MEM_DMA_CTRL                            = 0,
    DMA_MEM_TO_PERIPHERAL_DMA_CTRL                     = 1,
    DMA_PERIPHERAL_TO_MEM_DMA_CTRL                     = 2,
    DMA_PERIPHERAL_TO_PERIPHERAL_DMA_CTRL              = 3,
    DMA_PERIPHERAL_TO_PERIPHERAL_DEST_PERIPHERAL_CTRL  = 4,
    DMA_MEM_TO_PERIPHERAL_PERIPHERAL_CTRL              = 5,
    DMA_PERIPHERAL_TO_MEM_PERIPHERAL_CTRL              = 6,
    DMA_PERIPHERAL_TO_PERIPHERAL_SRC_PERIPHERAL_CTRL   = 7,
} DMA_eFlowControl;

/*
 * Description:
 *  Constants defining the size (in 32 bit words) of reserved spaces in the
 *  DMA controllers address space
 *
 */

#define DMA_NUM_RSRVD_WRDS_BEFORE_CHANNELS      ( (0x100 - 0x038) >> 2 )
#define DMA_NUM_RSRVD_WRDS_BEFORE_PERIPHERAL_ID ( (0xfe0 - 0x500) >> 2 )

#define DMA_SOURCE_INC						(1<<26)
#define DMA_DEST_INC						(1<<27)

#define DMA_HOST_2_MEM						0
#define DMA_MEM_2_HOST						1

#define DMA_CHANNEL_ENABLE					1

#define MAX_DMAC_CHANNELS			4
#define DEFAULT_TRANS_SIZE			512

void DMAC_Init(void);

int DMAPeri2MemoryDC(int channel,int width,int burstsize,int len,//host to firmwire
					volatile void *periaddr,void *maddr);

int DMAMemory2PeriFlash(int channel,int width,int burstsize,int len,//firmware to host
					void *maddr,volatile void *periaddr);
int DMAPeri2MemoryFlash(int channel,int width,int burstsize,int len,//host to firmwire
					volatile void *periaddr,void *maddr);
					
void DMAIntHandler(void);

#endif /* __DMAC_H__ */
