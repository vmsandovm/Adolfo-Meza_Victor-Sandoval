/**********************************************************************************************
                         ITESO
Module: Reset_Sync
Description:
    Sincronizador de reset para un dominio de reloj. El reset se aplica de forma asincrona
    (sin esperar al reloj) y se libera de forma sincrona, 2 flancos de clk despues de que
    rst_async sube y el PLL amarra. Asi todos los flip-flops del dominio salen del reset en el
    mismo ciclo. Se instancia uno por cada reloj (5 MHz de la UART y 111 MHz del core).
    Input:
        - clk: Reloj del dominio.
        - rst_async: Reset de entrada, activo en bajo.
        - locked: 1 cuando el PLL tiene sus relojes estables (entra como dato, no como reset).
    Output:
        - rst_sync: Reset del dominio, activo en bajo y sincronizado a clk al liberarse.
    Owner: Adolfo Meza
    Date: 25/11/2026
**********************************************************************************************/
module Reset_Sync (
    input  logic clk,
    input  logic rst_async,
    input  logic locked,

    output logic rst_sync
);

    logic ff1, ff2;

    //entra al reset sin esperar al reloj y sale 2 flancos despues de que el PLL amarro
    always_ff @(posedge clk or negedge rst_async) begin
        if (rst_async == 1'b0) begin
            ff1 <= 1'b0;
            ff2 <= 1'b0;
        end
        else begin
            ff1 <= locked;
            ff2 <= ff1;
        end
    end

    assign rst_sync = ff2;

endmodule