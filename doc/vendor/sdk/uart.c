#include "uart.h"

#define BAUDRATE 				115200
#define APB_CLOCK				40000000L
/**
 * @brief Get the UARTPrt pointer.
 * @note The function must be called after UARTInit().
 */
//USART_TypeDef *GetUARTPtr(void)
//{
//	return USART;
//}

/**
 * @brief Initialise the UART device.
 * @param None
 * @retval None
 */
void UARTInit(void)
{
	uint32_t div;

	USART->CR = 0x0;                                        /* disable UART */
	div = (int)((APB_CLOCK/BAUDRATE) * 1000) / 16;
	USART->IBRD = div/1000;                                 /* configure baud rate UARTFBRD */
	USART->FBRD = ((div%1000)*64+500)/1000;                 /* configure baud rate UARTFBRD */
	USART->LCR_H = (0x3<<5);                                /* configure data width, ecc, */
	//USART->LCR_H = (0x3<<5)|(0x1<<4);                     /* configure data width, ecc, Enable FIFOs */
	USART->ICR = 0x0;                                       /* clear IRQ */
    //USART->CR = 0x1;                                      /* enable UART */
    USART->IMSC |= (0x1<<4);                             // interrupt.3.7 //RXIM, Receive interrupt mask.
    //USART->DMACR |= 0x1;                                  // 可以收
    //USART->DMACR |= 0x3;
    //USART->DMACR |= 0x2;
	USART->CR = 0x301;                                      /* enable UART */	
}

/**
 * @brief Transmint/Receive DMA Enable.
 * @param None
 * @retval None
 */
void UART_DMAEnable(void)
{
	USART->DMACR |= 0x3;
}

void UART_DMADisable(void)
{
    USART->DMACR &= ~0x03;
}

/**
 * @brief Transmit a character.
 */
void UARTPutCh(uint8_t ch)
{
	USART->DR = ch;
	while (!((USART->FR)&(1<<7)));                          // wait until the transmit FIFO is empty
}

/**
 * @brief Receive a character.
 */
uint8_t UARTGetCh(void)
{
	//RXFF,Receive FIFO full, 
	while (!(USART->FR&(1<<6)));                             //wait for full
	return (USART->DR);
}

void UARTPutString(char *str)
{
	/*send data, if FIFO not FULL*/
	 while(*str)
	 {
//	 	while(!(USART->FR&(1<<5)));
		USART->DR = *str;
		//TXFF, Transmit FIFO full. 
		while((USART->FR&(1<<5))){}//wait for not null
	  	str++;
	 }
}

///*******************************************************************************
//	函数名：fputc
//	输  入:
//	输  出:
//	功能说明：
//	重定义putc函数，这样可以使用printf函数从串口1打印输出
//*/
//int fputc(int ch, FILE *f)
//{

//		USART->DR = ch;
//	
//		while (!((USART->FR)&(1<<7))){}	// wait until the transmit FIFO is empty

//		return ch;
//}

///*******************************************************************************
//	函数名：fputc
//	输  入:
//	输  出:
//	功能说明：
//	重定义getc函数，这样可以使用scanff函数从串口输入数据
//***************************************************************************/
//int fgetc(FILE *f)
//{
//	//RXFF,Receive FIFO full, 
//	while (!(USART->FR&(1<<6)));                             //wait for full
//	return (USART->DR);
//}
