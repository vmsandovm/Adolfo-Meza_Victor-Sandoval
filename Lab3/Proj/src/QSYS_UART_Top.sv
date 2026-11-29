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
    logic rst;

    pll PLL_50MHz (
        .refclk(Clk), .rst(~Reset),
        .outclk_0(clk_core), .outclk_1(clk_uart), .locked(locked)
    );

    //el sistema se queda en reset hasta que el PLL tiene sus relojes estables
    assign rst = Reset & locked;

    logic rst_uart, rst_core;       //reset ya sincronizado a cada reloj

    //los datos cruzan directo: no cambian mientras cruza su senal de control
    logic [7:0] rx_data, tx_data;
    logic received, rx_valid;       //pulso: UART -> core
    logic ready, tx_ready;          //nivel: UART -> core
    logic tx_start, tx_send;        //nivel: core -> UART

    Reset_Sync reset_sync_uart (
        .clk(clk_uart), .rst_async(rst), .rst_sync(rst_uart)
    );

    Reset_Sync reset_sync_core (
        .clk(clk_core), .rst_async(rst), .rst_sync(rst_core)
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

    //el reset del core es activo en alto
    QSYS_Core #(.M(M), .N(N), .DEPTH(DEPTH)) core (
        .Clk(clk_core), .Reset(~rst_core), .Rx_Data(rx_data), .Rx_Valid(rx_valid), .Tx_Ready(tx_ready),
        .Tx_Data(tx_data), .Tx_Start(tx_start), .Flush_Busy()
    );

endmodule