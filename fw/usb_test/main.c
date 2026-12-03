#include <stdio.h>
#include <stdint.h>
#include <unistd.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>

#include "gpio_defs.h"
#include "timer.h"
#include "pano_io.h"
#include "usb_core.h"

#define DEBUG_LOGGING         1
#define VERBOSE_DEBUG_LOGGING 1
#include "log.h"

//-----------------------------------------------------------------
// Defines:
//-----------------------------------------------------------------
#define USB_CTRL          0x0
    #define USB_CTRL_TX_FLUSH                    8
    #define USB_CTRL_TX_FLUSH_SHIFT              8
    #define USB_CTRL_TX_FLUSH_MASK               0x1

    #define USB_CTRL_PHY_DMPULLDOWN              7
    #define USB_CTRL_PHY_DMPULLDOWN_SHIFT        7
    #define USB_CTRL_PHY_DMPULLDOWN_MASK         0x1

    #define USB_CTRL_PHY_DPPULLDOWN              6
    #define USB_CTRL_PHY_DPPULLDOWN_SHIFT        6
    #define USB_CTRL_PHY_DPPULLDOWN_MASK         0x1

    #define USB_CTRL_PHY_TERMSELECT              5
    #define USB_CTRL_PHY_TERMSELECT_SHIFT        5
    #define USB_CTRL_PHY_TERMSELECT_MASK         0x1

    #define USB_CTRL_PHY_XCVRSELECT_SHIFT        3
    #define USB_CTRL_PHY_XCVRSELECT_MASK         0x3

    #define USB_CTRL_PHY_OPMODE_SHIFT            1
    #define USB_CTRL_PHY_OPMODE_MASK             0x3

    #define USB_CTRL_ENABLE_SOF                  0
    #define USB_CTRL_ENABLE_SOF_SHIFT            0
    #define USB_CTRL_ENABLE_SOF_MASK             0x1

#define USB_STATUS        0x4
    #define USB_STATUS_SOF_TIME_SHIFT            16
    #define USB_STATUS_SOF_TIME_MASK             0xffff

    #define USB_STATUS_RX_ERROR                  2
    #define USB_STATUS_RX_ERROR_SHIFT            2
    #define USB_STATUS_RX_ERROR_MASK             0x1

    #define USB_STATUS_LINESTATE_BITS_SHIFT      0
    #define USB_STATUS_LINESTATE_BITS_MASK       0x3

#define USB_IRQ_ACK       0x8
    #define USB_IRQ_ACK_DEVICE_DETECT            3
    #define USB_IRQ_ACK_DEVICE_DETECT_SHIFT      3
    #define USB_IRQ_ACK_DEVICE_DETECT_MASK       0x1

    #define USB_IRQ_ACK_ERR                      2
    #define USB_IRQ_ACK_ERR_SHIFT                2
    #define USB_IRQ_ACK_ERR_MASK                 0x1

    #define USB_IRQ_ACK_DONE                     1
    #define USB_IRQ_ACK_DONE_SHIFT               1
    #define USB_IRQ_ACK_DONE_MASK                0x1

    #define USB_IRQ_ACK_SOF                      0
    #define USB_IRQ_ACK_SOF_SHIFT                0
    #define USB_IRQ_ACK_SOF_MASK                 0x1

#define USB_IRQ_STS       0xc
    #define USB_IRQ_STS_DEVICE_DETECT            3
    #define USB_IRQ_STS_DEVICE_DETECT_SHIFT      3
    #define USB_IRQ_STS_DEVICE_DETECT_MASK       0x1

    #define USB_IRQ_STS_ERR                      2
    #define USB_IRQ_STS_ERR_SHIFT                2
    #define USB_IRQ_STS_ERR_MASK                 0x1

    #define USB_IRQ_STS_DONE                     1
    #define USB_IRQ_STS_DONE_SHIFT               1
    #define USB_IRQ_STS_DONE_MASK                0x1

    #define USB_IRQ_STS_SOF                      0
    #define USB_IRQ_STS_SOF_SHIFT                0
    #define USB_IRQ_STS_SOF_MASK                 0x1

#define USB_IRQ_MASK      0x10
    #define USB_IRQ_MASK_DEVICE_DETECT           3
    #define USB_IRQ_MASK_DEVICE_DETECT_SHIFT     3
    #define USB_IRQ_MASK_DEVICE_DETECT_MASK      0x1

    #define USB_IRQ_MASK_ERR                     2
    #define USB_IRQ_MASK_ERR_SHIFT               2
    #define USB_IRQ_MASK_ERR_MASK                0x1

    #define USB_IRQ_MASK_DONE                    1
    #define USB_IRQ_MASK_DONE_SHIFT              1
    #define USB_IRQ_MASK_DONE_MASK               0x1

    #define USB_IRQ_MASK_SOF                     0
    #define USB_IRQ_MASK_SOF_SHIFT               0
    #define USB_IRQ_MASK_SOF_MASK                0x1

#define USB_XFER_DATA     0x14
    #define USB_XFER_DATA_TX_LEN_SHIFT           0
    #define USB_XFER_DATA_TX_LEN_MASK            0xffff

#define USB_XFER_TOKEN    0x18
    #define USB_XFER_TOKEN_START                 31
    #define USB_XFER_TOKEN_START_SHIFT           31
    #define USB_XFER_TOKEN_START_MASK            0x1

    #define USB_XFER_TOKEN_IN                    30
    #define USB_XFER_TOKEN_IN_SHIFT              30
    #define USB_XFER_TOKEN_IN_MASK               0x1

    #define USB_XFER_TOKEN_ACK                   29
    #define USB_XFER_TOKEN_ACK_SHIFT             29
    #define USB_XFER_TOKEN_ACK_MASK              0x1

    #define USB_XFER_TOKEN_PID_DATAX             28
    #define USB_XFER_TOKEN_PID_DATAX_SHIFT       28
    #define USB_XFER_TOKEN_PID_DATAX_MASK        0x1

    #define USB_XFER_TOKEN_PID_BITS_SHIFT        16
    #define USB_XFER_TOKEN_PID_BITS_MASK         0xff

    #define USB_XFER_TOKEN_DEV_ADDR_SHIFT        9
    #define USB_XFER_TOKEN_DEV_ADDR_MASK         0x7f

    #define USB_XFER_TOKEN_EP_ADDR_SHIFT         5
    #define USB_XFER_TOKEN_EP_ADDR_MASK          0xf

#define USB_RX_STAT       0x1c
    #define USB_RX_STAT_START_PEND               31
    #define USB_RX_STAT_START_PEND_SHIFT         31
    #define USB_RX_STAT_START_PEND_MASK          0x1

    #define USB_RX_STAT_CRC_ERR                  30
    #define USB_RX_STAT_CRC_ERR_SHIFT            30
    #define USB_RX_STAT_CRC_ERR_MASK             0x1

    #define USB_RX_STAT_RESP_TIMEOUT             29
    #define USB_RX_STAT_RESP_TIMEOUT_SHIFT       29
    #define USB_RX_STAT_RESP_TIMEOUT_MASK        0x1

    #define USB_RX_STAT_IDLE                     28
    #define USB_RX_STAT_IDLE_SHIFT               28
    #define USB_RX_STAT_IDLE_MASK                0x1

    #define USB_RX_STAT_RESP_BITS_SHIFT          16
    #define USB_RX_STAT_RESP_BITS_MASK           0xff

    #define USB_RX_STAT_COUNT_BITS_SHIFT         0
    #define USB_RX_STAT_COUNT_BITS_MASK          0xffff

#define USB_WR_DATA       0x20
    #define USB_WR_DATA_DATA_SHIFT               0
    #define USB_WR_DATA_DATA_MASK                0xff

#define USB_RD_DATA       0x20
    #define USB_RD_DATA_DATA_SHIFT               0
    #define USB_RD_DATA_DATA_MASK                0xff

#define REG_WR(reg, wr_data)       *((volatile uint32_t *)(reg)) = (wr_data)
#define REG_RD(reg)                *((volatile uint32_t *)(reg))

struct usb_device gRootHubDev;

void DumpUsbRegs(void);
void SofTest(void);

static uint32_t usbhw_reg_read(uint32_t addr)
{
    return *((volatile uint32_t*)(CONFIG_USB_BASE + addr));
}

//-----------------------------------------------------------------
// main
//-----------------------------------------------------------------
int main(int argc, char *argv[])
{
    int i;
    unsigned char Buf[256];
    int Id = 0;
    uint32_t Temp;
    uint32_t Led;
    int Fast = 0;
    int Err;

    LOG("usb_test compiled " __DATE__ " " __TIME__ "\n");

    DumpUsbRegs();
    usbhw_init(CONFIG_USB_BASE);

// Set LED GPIO's to output
    Temp = REG_RD(GPIO_BASE + GPIO_DIRECTION);
    Temp |= GPIO_BIT_RED_LED | GPIO_BIT_GREEN_LED |GPIO_BIT_BLUE_LED | GPIO_BIT_USB_RESET;
    REG_WR(GPIO_BASE + GPIO_DIRECTION,Temp);
 // reset USB subsystem
#if 0
    LOG("USB registers before reset:\n");
    DumpUsbRegs();
#endif

    REG_WR(GPIO_BASE + GPIO_OUTPUT_SET,GPIO_BIT_USB_RESET);
    LOG("USB reset\n");
    timer_sleep(10);
    REG_WR(GPIO_BASE + GPIO_OUTPUT_CLR,GPIO_BIT_USB_RESET);
 // give the hub time to come out of reset before talking to it
    timer_sleep(50);
    LOG("Calling usbhw_reset()\n");
    usbhw_reset();

#if 0
    LOG("USB registers after reset:\n");
    DumpUsbRegs();

    LOG("calling usb_configure_device()\n");
    Err = usb_configure_device(&gRootHubDev,1);
    LOG("usb_configure_device returned %d\n",Err);
#endif

    Led = GPIO_BIT_RED_LED;
    for(; ; ) {
       REG_WR(GPIO_BASE + GPIO_OUTPUT,Led);
       for(i = 0; i < (Fast ? 3 : 10); i++) {
          timer_sleep(50);
       }
       REG_WR(GPIO_BASE + GPIO_OUTPUT,0);
       for(i = 0; i < (Fast ? 3 : 10); i++) {
          timer_sleep(50);
       }
       switch(Led) {
          case GPIO_BIT_RED_LED:
             Led = GPIO_BIT_GREEN_LED;
             break;

          case GPIO_BIT_GREEN_LED:
             Led = GPIO_BIT_BLUE_LED;
             break;

          case GPIO_BIT_BLUE_LED:
             Led = GPIO_BIT_RED_LED;
             break;
       }
    }

    return 0;
}

void DumpUsbRegs()
{
   uint32_t Value;

   Value = usbhw_reg_read(USB_CTRL);
   LOG_R("USB_CTRL: 0x%x\n",Value);

   Value = usbhw_reg_read(USB_STATUS);
   LOG_R("USB_STATUS: 0x%x\n",Value);
   LOG_R("  SOF_TIME 0x%x\n",
           (Value >> USB_STATUS_SOF_TIME_SHIFT) & USB_STATUS_SOF_TIME_MASK);
   LOG_R("  RX_ERROR %d\n",
           (Value >> USB_STATUS_RX_ERROR_SHIFT) & USB_STATUS_RX_ERROR_MASK);
   LOG_R("  LINESTATE %d\n",
           (Value >> USB_STATUS_LINESTATE_BITS_SHIFT) & USB_STATUS_LINESTATE_BITS_MASK);

   Value = usbhw_reg_read(USB_IRQ_ACK);
   LOG_R("USB_IRQ_ACK: 0x%x\n",Value);
   LOG_R("  IRQ_ACK %d\n",
           (Value >> USB_IRQ_ACK_DEVICE_DETECT_SHIFT) & USB_IRQ_ACK_DEVICE_DETECT_MASK);
   LOG_R("  IRQ_ACK_ERR %d\n",
           (Value >> USB_IRQ_ACK_ERR_SHIFT) & USB_IRQ_ACK_ERR_MASK);
   LOG_R("  IRQ_ACK_DONE %d\n",
           (Value >> USB_IRQ_ACK_DONE_SHIFT) & USB_IRQ_ACK_DONE_MASK);
   LOG_R("  IRQ_ACK_SOF %d\n",
           (Value >> USB_IRQ_ACK_DONE_SHIFT) & USB_IRQ_ACK_DONE_MASK);

   LOG_R("USB_IRQ_STS: 0x%x\n",usbhw_reg_read(0xc));


   LOG_R("USB_IRQ_MASK: 0x%x\n",usbhw_reg_read(0x10));

   Value = usbhw_reg_read(USB_RX_STAT);
   LOG_R("USB_RX_STAT: 0x%x\n",Value);
   LOG_R("  START_PEND %d\n",
           (Value >> USB_RX_STAT_START_PEND_SHIFT) & USB_RX_STAT_START_PEND_MASK);
   LOG_R("  CRC_ERR %d\n",
           (Value >> USB_RX_STAT_CRC_ERR_SHIFT) & USB_RX_STAT_CRC_ERR_MASK);
   LOG_R("  RESP_TIMEOUT %d\n",
           (Value >> USB_RX_STAT_RESP_TIMEOUT_SHIFT) & USB_RX_STAT_RESP_TIMEOUT_MASK);
   LOG_R("  STAT_IDLE %d\n",
           (Value >> USB_RX_STAT_IDLE_SHIFT) & USB_RX_STAT_IDLE_MASK);
   LOG_R("  RESP_BITS %d\n",
           (Value >> USB_RX_STAT_RESP_BITS_SHIFT) & USB_RX_STAT_RESP_BITS_MASK);
   LOG_R("  COUNTS_BITS %d\n",
           (Value >> USB_RX_STAT_COUNT_BITS_SHIFT) & USB_RX_STAT_COUNT_BITS_MASK);

}

void SofTest()
{
   uint32_t LastValue = 0xffffffff;
   uint32_t Values[16];
   int i = 0;
   int Loops = 0;
   
   memset(Values,0xff,sizeof(Values));

   for(Loops = 0; Loops < 100000; Loops++) {
      uint32_t Value;

      Value = usbhw_reg_read(USB_STATUS);
      Value = (Value >> USB_STATUS_SOF_TIME_SHIFT) & USB_STATUS_SOF_TIME_MASK;
      if(LastValue != Value) {
         LastValue = Value;
         Values[i++] = Value;
         if(i == 16) {
             break;
         }
      }
   }

   for(i = 0; i < 16; i++ ) {
      LOG_R("  SOF_TIME %d 0x%x\n",Values[i],Values[i]);
   }
}
