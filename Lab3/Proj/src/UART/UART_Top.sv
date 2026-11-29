/**********************************************************************************************
                         ITESO
Module: UART_Top
Description:
    UART completa (Rx y Tx) del Lab 2, separada en su propio modulo para conectarla al QSYS.
    Frame: start, 8 datos (LSB primero), paridad impar y stop (manda 2 bits de stop, recibe
    con 1 o 2). Es half-duplex: Tx_ready tambien baja mientras se recibe un frame.
        - Rx: Synchronizer -> SIPO_register -> Parity_error.
        - Tx: registro hold (PIPO) -> PISO -> Tx_Frame. El byte se guarda con Tx_send, por
              lo que Tx_data puede cambiar durante el frame.
        - UART_FSM controla los dos lados.
    Parameters:
        - CLKS_PER_BIT: Ciclos de reloj por bit (5 MHz / 115200 = 43).
    Input:
        - Clk: Reloj de la UART (5 MHz).
        - Reset: Reset, activo en bajo.
        - Pin_rx: Linea serie de entrada.
        - Tx_data [7:0]: Byte a transmitir.
        - Tx_send: Peticion de transmision, activa en alto.
    Output:
        - Pin_tx: Linea serie de salida.
        - Rx_data [7:0]: Byte recibido, estable hasta que empieza el siguiente frame.
        - Rx_received: Pulso por cada byte recibido sin error de paridad.
        - Tx_ready: 1 cuando la UART esta libre para transmitir.
    Owner: Adolfo Meza
    Date: 28/11/2026
**********************************************************************************************/
import Poli_Register_Modes_pkg::*;

module UART_Top #(
    parameter int CLKS_PER_BIT = 43
)(
    input  logic       Clk,
    input  logic       Reset,
    input  logic       Pin_rx,
    input  logic [7:0] Tx_data,
    input  logic       Tx_send,

    output logic       Pin_tx,
    output logic [7:0] Rx_data,
    output logic       Rx_received,
    output logic       Tx_ready
);

    localparam int UART_DW        = 8;
    localparam string PARITY_TYPE = "ODD";

// Rx
    logic rx_sync_w;
    logic SIPO_load_w;
    logic en_parity_w;
    logic parity_error_w;

// Tx
    logic [UART_DW-1:0] Tx_hold_w;
    logic [UART_DW-1:0] Piso_w;
    logic Tx_serial_w;
    logic Tx_enb_w;
    logic Tx_load_shift_w;
    logic Tx_parity_control_w;
    logic Tx_start_control_w;
    logic Tx_data_control_w;

    Synchronizer Rx_synchronizer (
        .clk(Clk), .rst(Reset),
        .rx_async(Pin_rx), .rx_sync(rx_sync_w)
    );

    SIPO_register #( .DW(UART_DW) ) Rx_sipo (
        .clk(Clk), .rst(Reset),
        .SIPO_load(SIPO_load_w), .rx_sync(rx_sync_w),
        .Data_out(Rx_data)
    );

    Parity_error #( .DW(UART_DW), .PARITY_TYPE(PARITY_TYPE) ) Rx_parity (
        .Data_out(Rx_data), .en_parity(en_parity_w), .parity_bit(rx_sync_w),
        .parity_error(parity_error_w)
    );

    //guarda el byte durante todo el frame, Tx_data puede cambiar despues de Tx_send
    Poli_Register #( .DW(UART_DW), .MODE(PIPO_MODE) ) Tx_hold_reg (
        .clk(Clk), .sync_reset(Reset), .enb(Tx_send),
        .load_shift(1'b1), .inp(Tx_data),
        .out(Tx_hold_w)
    );

    Poli_Register #( .DW(UART_DW), .MODE(PISO_LSB_CIRC_MODE) ) Tx_piso (
        .clk(Clk), .sync_reset(Reset), .enb(Tx_enb_w),
        .load_shift(Tx_load_shift_w), .inp(Tx_hold_w),
        .out(Piso_w)
    );
    assign Tx_serial_w = Piso_w[0];

    //Start_tx de la FSM es activo en bajo, por eso entra negado
    UART_FSM #( .CLKS_PER_BIT(CLKS_PER_BIT) ) UART_control (
        .Clk(Clk), .Reset(Reset),
        .Rx_sync(rx_sync_w), .Parity_error(parity_error_w),
        .Start_tx(~Tx_send), .Parity(1'b1),
        .SIPO_load(SIPO_load_w), .En_parity(en_parity_w), .Received(Rx_received),
        .load_shift(Tx_load_shift_w), .enb(Tx_enb_w),
        .Parity_control(Tx_parity_control_w), .Start_control(Tx_start_control_w),
        .Data_control(Tx_data_control_w), .Ready(Tx_ready)
    );

    Tx_Frame #( .DW(UART_DW) ) Tx_frame (
        .Input(Tx_hold_w), .Reset(Reset), .Data(Tx_serial_w),
        .Parity_control(Tx_parity_control_w), .Start_control(Tx_start_control_w),
        .Data_control(Tx_data_control_w),
        .Output(Pin_tx)
    );

endmodule