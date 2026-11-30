/**********************************************************************************************
                         ITESO
Module: QSYS_Core v2
Description:
    MiniTop de QSYS. 
		- Decoder:      Interpreta los bytes de RX.
		- FIFO_in:      M FiFo (for generate) de ancho 8 + $clog2(N), guardan {dst, dato}.
		- Arbitros:     arbitros Round Robin (for generate), uno por oFIFO.
      - FIFO_out:     N FiFo (for generate) de 8 bits.
      - Flush_FSM:    Vacia las out_FIFOs por TX con el comando 0xEE.
    Interconexion en dos fases.
		Fase 0 (decide)
			- Los arbitros calculan el grant (Enable_Arb = Enable_Mux && Phase == 0) y se guarda en 
			Grant_q, Grant_Valid_q y Grant_Index_q.
		Fase 1 (mover): 
			- Con los grants registrados se hace pop a las in_FIFOs y push a las out_FIFOs.
			- Request[j][i] = Enable_Mux && !Empty_in[i] && (dst de la cabeza de in_FIFO i == j).
			- Pop_in[i] = OR de Grant_q[j][i] (cada cabeza tiene un solo destino).
			- Push_out[j] = Grant_Valid_q[j]; Data_out[j] = dato de la in_FIFO ganadora (Grant_Index_q).
    Si la out_FIFO destino esta llena, el arbitro igual da grant y la in_FIFO hace pop; la out_FIFO
    ignora el push y el dato se pierde (comportamiento del "QSYS behavior").
    Parameters:
        - M: Numero de in_FIFOs (minimo 2).
        - N: Numero de out_FIFOs y arbitros (minimo 2).
        - DEPTH: Profundidad de cada FIFO.
    Input:
        - Clk: Reloj de 111 MHz.
        - Reset: Reset asincrono, activo en bajo.
        - Rx_Data [7:0]: Byte recibido (desde el "CDC" por el cambio de dominio).
        - Rx_Valid: Pulso de 1 ciclo por byte recibido (desde el CDC).
        - Tx_Ready: UART TX libre (Ready sincronizado, desde el CDC).
    Output:
        - Tx_Data [7:0]: Byte a transmitir (hacia el CDC).
        - Tx_Start: Peticion de transmision, nivel activo en alto (hacia el CDC).
        - Flush_Busy: 1 mientras se ejecuta el 0xEE.
    Cambios v2:
        - Antes: grant -> pop/push combinacional en el mismo ciclo. La ruta
          in_FIFO -> Request -> arbitro -> Pop -> Ram -> Data_Out de la in_FIFO era un lazo de 1 ciclo.
        - Ahora: dos fases. El grant se registra (fase 0) y el pop/push se hace en el siguiente ciclo (fase 1).
          Los arbitros solo deciden en la fase 0, asi cada grant se usa una sola vez (no hay doble pop).
        - Por que: con M = 16 y N = 8 el lazo no llegaba a 111 MHz (91 MHz aun con Arbitros v2 y FiFo v3).
          Con dos fases la ruta se parte a la mitad: Fmax 123.5 MHz (Slow 85C).
        - Costo: cada arbitro mueve un dato cada 2 ciclos (55 M datos/s), muy arriba de lo que trae la
          UART. El orden de los datos es el mismo que en el "QSYS behavior", cada paso dura 2 ciclos.
    Owner: Victor Manuel Sandoval Maciel
    Date: 16/11/2026
**********************************************************************************************/

module QSYS_Core #(
    parameter M     = 16,
    parameter N     = 8,
    parameter DEPTH = 16
)(
    input logic Clk,
    input logic Reset,
    input logic [7:0] Rx_Data,
    input logic Rx_Valid,
    input logic Tx_Ready,

    output logic [7:0] Tx_Data,
    output logic Tx_Start,
    output logic Flush_Busy
);

    localparam DST_WIDTH  = $clog2(N);      // Destino
    localparam SRC_WIDTH  = $clog2(M);      // Fuente
    localparam IN_WIDTH  = 8 + DST_WIDTH;   // {dst, dato}

/* Decoder */
    logic Enable_Mux;
    logic Start_Flush;

/* In_FIFOs */
    logic [IN_WIDTH-1:0] Data_in;       // compartido por las M iFIFOs
    logic [IN_WIDTH-1:0] Head_in [M];	// cabeza de cada in_FIFO {dst, dato}: osea dst para Request, dato para el mux
    
    logic Push_in  [M];
    logic Pop_in   [M];
    logic Full_in  [M];
    logic Empty_in [M];

/* arbitros */
    logic Request     [N][M];
    logic Grant       [N][M];
    logic Grant_Valid [N];
    logic [SRC_WIDTH-1:0] Grant_Index [N];

/* 
	Dos fases: 
		0 = decidir (arbitros), 
		1 = mover (pop / push con los grants registrados) 
*/
    logic Phase;										// fase actual (Para alterna cada ciclo)
    logic Enable_Arb;                       	// Enable de los arbitros, solo en fase 0
    logic Grant_q       [N][M];             	// grants registrados
    logic Grant_Valid_q [N];						// grant valido registrado, da el push a la out_FIFO
    logic [SRC_WIDTH-1:0] Grant_Index_q [N];	// ganador registrado, se selecciona el dato del mux hacia la out_FIFO

/* out_FIFOs */
    logic [7:0] Data_out [N];
    logic [7:0] Head_out [N];
    
    logic Push_out  [N];
    logic Pop_out   [N];
    logic Full_out  [N];
    logic Empty_out [N];

/* Decoder */
    Decoder #(.M(M), .N(N)) decoder (
        .Clk(Clk), .Reset(Reset), .Rx_Data(Rx_Data), .Rx_Valid(Rx_Valid),
        
        .Push_in(Push_in), .Data_in(Data_in), .Enable_Mux(Enable_Mux), .Start_Flush(Start_Flush)
    );

/* FIFO_in: M in_FIFOs */
    genvar i;
    generate
        for (i = 0; i < M; i++) begin : gen_fifo_in
            FiFo #(.Width(IN_WIDTH), .Depth(DEPTH)) FiFo (
                .Clk(Clk), .Reset(Reset), .Push(Push_in[i]), .Pop(Pop_in[i]),

                .DataInput(Data_in), .DataOutput(Head_in[i]), .Full(Full_in[i]), .Empty(Empty_in[i])
            );
        end
    endgenerate

// Generador de peticiones
// la in_FIFO i pide al arbitro j si el dst es j
    always_comb begin
        for (int j = 0; j < N; j++) begin
            for (int k = 0; k < M; k++) begin
                if ((Enable_Mux == 1'b1) && (Empty_in[k] == 1'b0) && (Head_in[k][IN_WIDTH-1:8] == j))
                    Request[j][k] = 1'b1;
                else
                    Request[j][k] = 1'b0;
            end
        end
    end

/*	Fase: Aqui alterna 0, 1, 0, 1 y asi */
    always_ff @(posedge Clk or negedge Reset) begin
        if (Reset == 1'b0)
            Phase <= 1'b0;
        else
            Phase <= ~Phase;
    end

/* Aqui los arbitros solo deciden en la fase 0 */
    always_comb begin
        if ((Enable_Mux == 1'b1) && (Phase == 1'b0))
            Enable_Arb = 1'b1;
        else
            Enable_Arb = 1'b0;
    end

/* Arbitros */
    genvar j;
    generate
        for (j = 0; j < N; j++) begin : gen_arbitro
            Arbitros #(.NUM_REQUEST(M)) u_arbitro (
                .Clk(Clk), .Reset(Reset), .Enable(Enable_Arb), .Request(Request[j]),

                .Grant(Grant[j]),.Grant_Valid(Grant_Valid[j]), .Grant_Index(Grant_Index[j])
            );
        end
    endgenerate

/* Registro de grants: se capturan al final de la fase 0 y se usan en la fase 1.
   En la fase 1 los arbitros estan apagados, asi que al final de la fase 1 se capturan ceros. */
    always_ff @(posedge Clk or negedge Reset) begin
        if (Reset == 1'b0) begin
            for (int n = 0; n < N; n++) begin
                Grant_Valid_q[n] <= 1'b0;
                Grant_Index_q[n] <= '0;
                for (int k = 0; k < M; k++)
                    Grant_q[n][k] <= 1'b0;
            end
        end else begin
            for (int n = 0; n < N; n++) begin
                Grant_Valid_q[n] <= Grant_Valid[n];
                Grant_Index_q[n] <= Grant_Index[n];
                for (int k = 0; k < M; k++)
                    Grant_q[n][k] <= Grant[n][k];
            end
        end
    end

/* Pop de las in_FIFO (fase 1, con los grants registrados) */
    always_comb begin
        for (int k = 0; k < M; k++) begin
            Pop_in[k] = 1'b0;
            for (int n = 0; n < N; n++) begin
                if (Grant_q[n][k] == 1'b1)
                    Pop_in[k] = 1'b1;
            end
        end
    end

// Mux
// la out_FIFO j recibe el dato de la in_FIFO ganadora (fase 1, la cabeza aun no cambia) */
    always_comb begin
        for (int n = 0; n < N; n++) begin
            Push_out[n] = Grant_Valid_q[n];
            Data_out[n] = Head_in[Grant_Index_q[n]][7:0];
        end
    end

/* FIFO_out: N out_FIFOs */
    generate
        for (j = 0; j < N; j++) begin : gen_fifo_out
            FiFo #(.Width(8), .Depth(DEPTH)) u_fifo (
                .Clk(Clk), .Reset(Reset), .Push(Push_out[j]), .Pop(Pop_out[j]), .DataInput(Data_out[j]),
                
                .DataOutput(Head_out[j]), .Full(Full_out[j]), .Empty(Empty_out[j])
            );
        end
    endgenerate

/* Flush FSM */
    Flush_FSM #(.N(N)) flush (
        .Clk(Clk), .Reset(Reset), .Start_Flush(Start_Flush), .Empty_out(Empty_out), .Head_out(Head_out), 
        .Tx_Ready(Tx_Ready),

        .Pop_out(Pop_out), .Tx_Data(Tx_Data), .Tx_Start(Tx_Start), .Flush_Busy(Flush_Busy)
    );

endmodule

