/**********************************************************************************************
                         ITESO
Module: QSYS_pkg
Description:
    Constantes de los comandos de QSYS que llegan por la UART. 
    usado en Decoder.
        - 0xE0, 0xE1, 0xE2, 0xE4, 0xE8: Habilitacion de in_FIFO.
        - 0xF1 a 0xFF: Mensaje de 1 a 15 bytes (<CMD> <SRC> <DST> <datos>).
        - 0x55: Inicia el multiplexaje (arbitros).
        - 0xEE: Flush de las out_FIFOs por la UART.
    Owner: Victor Manuel Sandoval Maciel
    Date: 16/11/2026
**********************************************************************************************/
package QSYS_pkg;

    localparam logic [7:0] CMD_ENABLE_ALL = 8'hE0;
    localparam logic [7:0] CMD_ENABLE_1   = 8'hE1;
    localparam logic [7:0] CMD_ENABLE_2   = 8'hE2;
    localparam logic [7:0] CMD_ENABLE_4   = 8'hE4;
    localparam logic [7:0] CMD_ENABLE_8   = 8'hE8;

    localparam logic [3:0] CMD_FILL_HIGH  = 4'hF;  

    localparam logic [7:0] CMD_START_MUX  = 8'h55;
    localparam logic [7:0] CMD_FLUSH      = 8'hEE;

endpackage
