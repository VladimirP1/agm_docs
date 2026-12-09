#include "drv_dmac.h"
#include "SCM3.h"
#include "mempool.h"
#include "debug.h"

void DMAC_Init(void)
{
    int i;
    DMAC->Configuration = 0;
    for (i = 0; i < MAX_DMAC_CHANNELS; i++) { DMAC->sDmaChannels[i].Configuration = 0;}
    DMAC->IntErrorClear   = 0xFFFFFFFF;
    DMAC->IntTCClear      = 0xFFFFFFFF;
    DMAC->Configuration   = 1;
}

volatile u32 count = 0;
u8 firmware[1024];
void DMAIntHandler(void)
{
    // Clear interrupt
    DMAC->IntErrorClear |= 1<<1;
	DMAC->IntTCClear |= 1<<1;
    DMAPeri2MemoryDC(1, DMA_WIDTH_32_BIT, DMA_BURST_1, 32,
            &(USART->DR), (void *)&firmware[32 * count]);
    count++;
    UARTPutCh(count + '0');
    UARTPutCh('\r');
    UARTPutCh('\n');
}

int DMAPeri2MemoryDC(int channel,int width,int burstsize,int len,//host to firmwire
					volatile void *periaddr,void *maddr)
{	
	if (DMAC == NULL)
	        return -1;
  
	DMAC->sDmaChannels[channel].SrcAddr = (UINT32)periaddr;
	DMAC->sDmaChannels[channel].DestAddr = (UINT32)maddr;
	DMAC->sDmaChannels[channel].LLI = 0; //AHB master 1
	
    DMAC->sDmaChannels[channel].Control = 
        (0x80000000) |                    /* [31]    I            - Terminal count interrupt enable bit */
                                          /* [30:28] Prot         - Protection                          */
        (DMA_DEST_INC) |                  /* [27]    DI           - Destination increment               */
        (0 << 26) |                       /* [26]    SI           - Source increment                    */
        (1 << 25) |                       /* [25]    D            - Destination AHB master select       */
        (0 << 24) |                       /* [24]    S            - Source AHB master select            */
        /*(DMA_WIDTH_32_BIT << 21)|*/     /* [23:21] DWidth       - Destination transfer width          */
        /*(width<<18)|*/                  /* [20:18] SWidth       - Source transfer width               */
        (7 << 15) |                       /* [17:15] DBSize       - Destination burst size              */
        (7 << 12) |                       /* [14:12] SBSize       - Source burst size                   */
        (len);                            /* [11:0]  TransferSize - Transfer size                       */
              
	DMAC->sDmaChannels[channel].Configuration = 0x9003;//ITC,DMA_PERIPHERAL_TO_MEM_DMA_CTRL,
                                          /* [31:19]                - Read undefined                    */
                                          /* [18]    H              - Halt                              */
                                          /* [17]    A              - Active                            */
                                          /* [16]    L              - lock                              */
                                          /* [15]    ITC            - Terminal count interrupt mask     */
                                          /* [14]    IE             - Interrupt error mask              */
                                          /* [13:11] FlowCntrl      - Flow control and transfer type    */
                                          /* [10]                   - Read undefined                    */
                                          /* [9:6]   DestPeripheral - Destination peripheral            */
                                          /* [5]                    - Read undefined                    */
                                          /* [4:1]   SrcPeripheral  - Source peripheral                 */
                                          /* [0]     E              - Channel enable                    */
                                          
	return 0;
}
int DMAMemory2PeriFlash(int channel,int width,int burstsize,int len,//firmware to host
					void *src,volatile void *dest)
{
	if (DMAC == NULL)
	        return -1;
	DMAC->IntErrorClear|= 1 << channel;
	DMAC->IntTCClear |= 1 << channel;
	DMAC->sDmaChannels[channel].SrcAddr = (UINT32)src;
	DMAC->sDmaChannels[channel].DestAddr = (UINT32)dest;
	DMAC->sDmaChannels[channel].LLI = 0;
	DMAC->sDmaChannels[channel].Control = 0x80000000|
                                     DMA_SOURCE_INC |
                                            (1<<24) |
                                            (2<<21) |       /* DWidth*/
                                            (2<<18) |       /* SWidth*/
                                            (1<<15) |       /*(burstsize<<15)*/
                                            (1<<12) |       /*(DMA_BURST_16<<12)*/
                                             0x0;
									
	DMAC->sDmaChannels[channel].Configuration = (1<<15) |
            (DMA_MEM_TO_PERIPHERAL_PERIPHERAL_CTRL<<11) |
                                                 (2<<6) |
                                                 (2<<1) |
                                      DMA_CHANNEL_ENABLE;		
	return 0;
}


int DMAPeri2MemoryFlash(int channel,int width,int burstsize,int len,//host to firmwire
					volatile void *periaddr,void *maddr)
{
    u32 Control;
	
	if (DMAC == NULL)
	        return -1;
	DMAC->IntErrorClear|= 1<<channel;
	DMAC->IntTCClear |= 1<<channel;
	DMAC->sDmaChannels[channel].SrcAddr = (UINT32)periaddr;
	DMAC->sDmaChannels[channel].DestAddr = (UINT32)maddr;
	DMAC->sDmaChannels[channel].LLI = 0;
	
	Control = 0x80000000 | DMA_DEST_INC| (1<<25)|   /*(DMA_WIDTH_32_BIT<<21)|*///Destination transfer width
								   /*(width<<18)|*/ //source transfer width
                                         (2<<21)|
                                        (2<<18)|
                                        (1<<15)|    //Destination burst size 
                                        (1<<12)|  //source burst size
                                        (0x0)   /*len*/; //transfer size	
	
	DMAC->sDmaChannels[channel].Control = Control;																	
	DMAC->sDmaChannels[channel].Configuration = (1<<15) | (DMA_PERIPHERAL_TO_MEM_PERIPHERAL_CTRL<<11)   | 
												      (0x3<<1) |
												      (0x1);
	return 0;
}
