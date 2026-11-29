/**********************************************************************************************
                         ITESO
Module: Arbitros
Description:
    Arbitro Round Robin. 
    Se revisan las peticiones, empezando por el apuntador de prioridad y da la vuelta, la primera peticion 
    activa recibe el grant(derecho, permiso o oportunidad, es combinacional). Al dar un grant, el apuntador pasa a ganador + 1. Sin Enable
    o sin peticiones no hay grant y el apuntador no se mueve.
    Parameters:
        - NUM_REQUEST: Numero de requests (Osea "M" en FIFO_in). Minimo 2 por que sino POINTER_WIDTH se aguita.
    Input:
        - Clk:                      
        - Reset:                    Reset, activo en alto.
        - Enable:                   Habilita el arbitraje ( para acomando 0x55).
        - Request [NUM_REQUEST]:    Request de cada solicitante.
    Output:
        - Grant [NUM_REQUEST]: Grant one-hot (a lo mas uno en 1).
        - Grant_Valid: 1 si hubo grant este ciclo (push a la oFIFO).
        - Grant_Index [$clog2(NUM_REQUEST)-1:0]: Indice del ganador (seleccion del mux).
    Para recordar:
        - $clog2 es usado para calcular el logaritmo base 2, lo que es util para "Saber cuantos bits se necesitan para representar un numero"
    Date: 16/11/2026
**********************************************************************************************/
module Arbitros #(
    parameter NUM_REQUEST=4
)(
    input logic Clk,
    input logic Reset,
    input logic Enable,
    input logic Request [NUM_REQUEST],

    output logic Grant [NUM_REQUEST],
    output logic Grant_Valid,
    output logic [$clog2(NUM_REQUEST)-1:0] Grant_Index
);
/* Ancho de bits necesarios para el puntero que apunta la entrada que tiene la prioridad mas alta en el momento */
    localparam POINTER_WIDTH = $clog2(NUM_REQUEST);

    logic [ POINTER_WIDTH-1:0] Pointer; // Apunta a prioridad mas alta
    logic [ POINTER_WIDTH-1:0] Winner;  // A quien se le dio el grant este ciclo

    logic Found;    // 1 si hubo grant este ciclo
    int Index;      // posicion revisada en la busqueda

/* Busqueda circular desde Pointer */
    always_comb begin
/* Setear todos los grants a 0 */
        for (int k = 0; k < NUM_REQUEST; k++)
            Grant[k] = 1'b0;
/* Tambien las senales */
        Found  = 1'b0;
        Winner = '0;
        Index  = 0;
    
        if (Enable == 1'b1) begin
/* Se recorren los request */            
            for (int k = 0; k < NUM_REQUEST; k++) begin
                Index = Pointer + k;
/* Si Index llega al tope se regresa */
                if (Index >= NUM_REQUEST)
                    Index = Index - NUM_REQUEST;    // en otras palabras da la vuelta
/* Si no tenemos found (Encontrado un ganador) y El request actual esta habilitado */
                if ((Found == 1'b0) && (Request[Index] == 1'b1)) begin
                    Grant[Index] = 1'b1;
                    Winner       = Index;
                    Found        = 1'b1;
                end
            end
        end
    end

/* Apuntador de prioridad: ganador + 1 */
    always_ff @(posedge Clk) begin
        if (Reset) begin
            Pointer <= '0;
        end else if (Found == 1'b1) begin
            if (Winner == NUM_REQUEST - 1)
                Pointer <= '0;
            else
                Pointer <= Winner + 1;
        end
    end

/* Salidas para el mux y el push de la out_FIFO */
    assign Grant_Valid = Found;
    assign Grant_Index = Winner;

endmodule