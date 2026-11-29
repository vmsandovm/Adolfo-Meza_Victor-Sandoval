/**********************************************************************************************
                         ITESO
Module: Arbitros v2
Description:
    Arbitro Round Robin.
    Se revisan las peticiones, empezando por el apuntador de prioridad y da la vuelta, la primera peticion o request
    activa recibe el grant(osea derecho, permiso o oportunidad, esto es combinacional). 
	 Al dar un grant, el apuntador pasa a ganador + 1. 
	 Sin Enable o sin peticiones no hay grant, entonces el apuntador no se mueve.
    La busqueda se resuelve con una mascara y dos codificadores de prioridad fija (en donde gana el indice mas bajo):
        1) Masked = Request solo en las posiciones >= Pointer.
        2) Si hay alguna peticion en Masked, gana la mas baja de Masked.
        3) Si no, gana la mas baja de Request (esto es "dar la vuelta").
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
    Cambios v2(Solo para fofo, borrar despues):
        - Antes:	un for con Index = Pointer + k, o sea Request[Index] con indice variable (un mux 16:1 por vuelta).
        - Ahora:	mascara + dos codificadores de prioridad fija, sin indices variables.
        - Te rpreguntaras por que: 
						con M = 16 la version anterior era la ruta critica y no llegaba a 111 MHz (Fmax 78 MHz, como vimos).
						El comportamiento es el mismo ciclo a ciclo, solo ahora hay menos logica en serie.
    Owner: Victor Manuel Sandoval Maciel
    Date: 16/11/2026
**********************************************************************************************/
module Arbitros #( parameter NUM_REQUEST=4 )(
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

    logic [ POINTER_WIDTH-1:0] Pointer; 			// Apunta a prioridad mas alta
    logic [ POINTER_WIDTH-1:0] Winner;  			// A quien se le dio el grant este ciclo

    logic Found;											// Bandera si hubo grant (1 es si)

    logic Masked [NUM_REQUEST];                 // Request solo desde Pointer hacia arriba
    logic Found_Masked;                         // hay peticion en Masked
    logic Found_All;                            // hay peticion en Request
    logic [POINTER_WIDTH-1:0] Winner_Masked;    // la mas baja de Masked
    logic [POINTER_WIDTH-1:0] Winner_All;       // la mas baja de Request

/* Mascara: se apagan las peticiones que estan antes de Pointer */
    always_comb begin
        for (int k = 0; k < NUM_REQUEST; k++) begin
            if (k >= Pointer)
                Masked[k] = Request[k];
            else
                Masked[k] = 1'b0;
        end
    end

/* Dos codificadores de prioridad fija: se recorre de arriba hacia abajo, el ultimo que asigna es el mas bajo */
    always_comb begin
        Found_Masked  = 1'b0;
        Winner_Masked = '0;
        Found_All     = 1'b0;
        Winner_All    = '0;

        for (int k = NUM_REQUEST - 1; k >= 0; k--) begin
            if (Masked[k] == 1'b1) begin
                Found_Masked  = 1'b1;
                Winner_Masked = k;
            end
            if (Request[k] == 1'b1) begin
                Found_All  = 1'b1;
                Winner_All = k;
            end
        end
    end

/* Seleccion del ganador: primero Masked, si no hay, Request (da la vuelta) */
    always_comb begin
/* Setear todos los grants a 0 */
        for (int k = 0; k < NUM_REQUEST; k++)
            Grant[k] = 1'b0;
/* Tambien las senales */
        Found  = 1'b0;
        Winner = '0;

        if (Enable == 1'b1) begin
            if (Found_Masked == 1'b1) begin
                Found  = 1'b1;
                Winner = Winner_Masked;
            end
            else if (Found_All == 1'b1) begin
                Found  = 1'b1;
                Winner = Winner_All;
            end
        end

        if (Found == 1'b1)
            Grant[Winner] = 1'b1;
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