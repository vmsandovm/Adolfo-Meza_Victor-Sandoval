/**********************************************************************************************
                         ITESO
Module: Bit_Sync
Description:
    Sincronizador de un bit de nivel entre dos dominios de reloj (CDC). El bit se registra
    primero en el dominio de origen, para que al otro reloj no le lleguen glitches, y despues
    pasa por dos flip-flops en el dominio de destino.
    Sirve para senales que duran varios ciclos del reloj de destino (Ready de la UART hacia el
    core y Tx_Start del core hacia la UART). Un pulso mas corto que el reloj de destino se
    puede perder.
    Input:
        - clk_src: Reloj del dominio de origen.
        - rst_src: Reset del dominio de origen, activo en bajo.
        - clk_dst: Reloj del dominio de destino.
        - rst_dst: Reset del dominio de destino, activo en bajo.
        - d: Bit que viene del dominio de origen.
    Output:
        - q: Bit ya sincronizado a clk_dst.
    Owner: Adolfo Meza
    Date: 25/11/2026
**********************************************************************************************/
module Bit_Sync (
    input logic clk_src, rst_src,
    input logic clk_dst, rst_dst,
    input logic d,

    output logic q
);

    logic src_ff;
    logic sync_ff1, sync_ff2;

    //se registra en el dominio de origen para que al otro reloj no le lleguen glitches
    always_ff @(posedge clk_src or negedge rst_src) begin
        if (rst_src == 1'b0)
            src_ff <= 1'b0;
        else
            src_ff <= d;
    end

    //el primer flop puede quedar metaestable, el segundo le da un ciclo para estabilizarse
    always_ff @(posedge clk_dst or negedge rst_dst) begin
        if (rst_dst == 1'b0) begin
            sync_ff1 <= 1'b0;
            sync_ff2 <= 1'b0;
        end
        else begin
            sync_ff1 <= src_ff;
            sync_ff2 <= sync_ff1;
        end
    end

    assign q = sync_ff2;

endmodule

