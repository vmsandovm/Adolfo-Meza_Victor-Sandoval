/**********************************************************************************************
                         ITESO
Module: QSYS_UART_Top
Description:
    Top del QSYS en la tarjeta DE10-Standard. Une el PLL, la UART, los sincronizadores de
    cruce de reloj (CDC) y el core.
        - PLL: del reloj de 50 MHz saca 111 MHz para el core y 5 MHz para la UART.
        - Reset_Sync: un sincronizador de reset por cada reloj.
        - UART_Top: recibe los comandos de la PC y transmite el flush (5 MHz).
        - Pulse_Sync: Received de la UART pasa al core como Rx_Valid de 1 ciclo.
        - Bit_Sync: Ready de la UART hacia el core y Tx_Start del core hacia la UART.
        - QSYS_Core: decoder, FIFOs, arbitros Round Robin y flush (111 MHz).
    Los buses de datos cruzan directo porque no cambian mientras cruza su senal de control.
    Parameters:
        - M: Numero de in_FIFOs.
        - N: Numero de out_FIFOs y arbitros.
        - DEPTH: Profundidad de cada FIFO.
        - CLKS_PER_BIT: Ciclos de reloj por bit de la UART (5 MHz / 115200 = 43).
    Input:
        - Clk: Reloj de 50 MHz de la tarjeta.
        - Reset: Boton KEY0, activo en bajo.
        - pin_rx: Linea serie que viene de la PC (GPIO[0]).
    Output:
        - pin_tx: Linea serie hacia la PC (GPIO[1]).
    Owner: Adolfo Meza
    Date: 25/11/2026
**********************************************************************************************/
module QSYS_UART_Top #(
    parameter M            = 16,
    parameter N            = 8,
    parameter DEPTH        = 16,
    parameter CLKS_PER_BIT = 43
)(
    input  logic Clk,
    input  logic Reset,
    input  logic pin_rx,

    output logic pin_tx
);

    logic clk_core;     // 111 MHz
    logic clk_uart;     // 5 MHz
    logic locked;

    //el IP del PLL pide el reset activo en alto
    pll PLL_50MHz (
        .refclk(Clk), .rst(~Reset),
        .outclk_0(clk_core), .outclk_1(clk_uart), .locked(locked)
    );

    logic rst_uart, rst_core;       //reset ya sincronizado a cada reloj

    //los datos cruzan directo: no cambian mientras cruza su senal de control
    logic [7:0] rx_data, tx_data;
    logic received, rx_valid;       //pulso: UART -> core
    logic ready, tx_ready;          //nivel: UART -> core
    logic tx_start, tx_send;        //nivel: core -> UART

    //el sistema se queda en reset hasta que el PLL tiene sus relojes estables
    Reset_Sync reset_sync_uart (
        .clk(clk_uart), .rst_async(Reset), .locked(locked), .rst_sync(rst_uart)
    );

    Reset_Sync reset_sync_core (
        .clk(clk_core), .rst_async(Reset), .locked(locked), .rst_sync(rst_core)
    );

    UART_Top #(.CLKS_PER_BIT(CLKS_PER_BIT)) uart (
        .Clk(clk_uart), .Reset(rst_uart), .Pin_rx(pin_rx), .Tx_data(tx_data), .Tx_send(tx_send),
        .Pin_tx(pin_tx), .Rx_data(rx_data), .Rx_received(received), .Tx_ready(ready)
    );

    Pulse_Sync rx_valid_sync (
        .clk_src(clk_uart), .rst_src(rst_uart),
        .clk_dst(clk_core), .rst_dst(rst_core),
        .pulse_in(received), .pulse_out(rx_valid)
    );

    Bit_Sync tx_ready_sync (
        .clk_src(clk_uart), .rst_src(rst_uart),
        .clk_dst(clk_core), .rst_dst(rst_core),
        .d(ready), .q(tx_ready)
    );

    Bit_Sync tx_start_sync (
        .clk_src(clk_core), .rst_src(rst_core),
        .clk_dst(clk_uart), .rst_dst(rst_uart),
        .d(tx_start), .q(tx_send)
    );

    QSYS_Core #(.M(M), .N(N), .DEPTH(DEPTH)) core (
        .Clk(clk_core), .Reset(rst_core), .Rx_Data(rx_data), .Rx_Valid(rx_valid), .Tx_Ready(tx_ready),
        .Tx_Data(tx_data), .Tx_Start(tx_start), .Flush_Busy()
    );

endmodule