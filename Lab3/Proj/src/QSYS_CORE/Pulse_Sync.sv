/**********************************************************************************************
                         ITESO
Module: Pulse_Sync
Description:
    Pasa un pulso de un dominio de reloj lento a uno rapido (CDC). El pulso se sincroniza con
    un Bit_Sync y despues un detector de flanco de subida entrega un solo ciclo de clk_dst por
    cada pulso de entrada.
    Se usa para Received de la UART (5 MHz) hacia Rx_Valid del core (111 MHz).
    El pulso de entrada debe durar mas de un ciclo de clk_dst y bajar antes del siguiente
    pulso, por eso solo sirve de reloj lento a reloj rapido.
    Input:
        - clk_src: Reloj del dominio de origen (lento).
        - rst_src: Reset del dominio de origen, activo en bajo.
        - clk_dst: Reloj del dominio de destino (rapido).
        - rst_dst: Reset del dominio de destino, activo en bajo.
        - pulse_in: Pulso en el dominio de origen.
    Output:
        - pulse_out: Pulso de 1 ciclo de clk_dst por cada pulso de entrada.
    Owner: Adolfo Meza
    Date: 25/11/2026
**********************************************************************************************/
module Pulse_Sync (
    input logic clk_src, rst_src,
    input logic clk_dst, rst_dst,
    input logic pulse_in,

    output logic pulse_out
);

    logic pulse_sync;
    logic prev_pulse_sync;


    Bit_Sync sync_unit (
        .clk_src(clk_src), .rst_src(rst_src),
        .clk_dst(clk_dst), .rst_dst(rst_dst),
        .d(pulse_in), .q(pulse_sync)
    );

    //el primer flop puede quedar metaestable, el segundo le da un ciclo para estabilizarse
    always_ff @(posedge clk_dst or negedge rst_dst) begin
        if (rst_dst == 1'b0)
            prev_pulse_sync <= 1'b0;
        else
            prev_pulse_sync <= pulse_sync;
    end

    //el pulso lento de src dura muchos ciclos de clk_dst, 
    //solo se deja pasar el primero
    assign pulse_out = pulse_sync & ~prev_pulse_sync;

endmodule