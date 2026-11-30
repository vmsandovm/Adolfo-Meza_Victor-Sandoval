/**********************************************************************************************
                         ITESO
Module: FiFo v3
Description:
    FIFO circular sobre una RAM instanciada de doble puerto. Mientras "Empty" = 0, DataOutput ya contiene la cabeza de la cola.
    Push con la FIFO llena y Pop con la FIFO vacia se ignoran. 
    Parameters:
        - Width: Ancho del dato en bits.
        - Depth: Numero de posiciones de la FIFO.
    Input:
        - Clk: Reloj del sistema (actua en posedge).
        - Reset: Reset asincrono, activo en bajo.
        - Push: Escribe DataInput al final de la cola.
        - Pop: Saca la cabeza de la cola.
        - DataInput [Width-1:0]: Dato a escribir.
    Output:
        - DataOutput [Width-1:0]: Cabeza de la cola (valida cuando Empty = 0).
        - Full: La cola tiene Depth datos.
        - Empty: La cola no tiene datos (registro).
    Cambios v3:
        - Antes: Empty = (Count == 0), una comparacion combinacional.
        - Ahora: Empty es un registro que se actualiza junto con Count.
        - Por que: Empty es el inicio de la ruta critica (Empty -> Request -> arbitro -> Pop -> Ram).
          Saliendo directo de un flip-flop la ruta arranca antes. Mismo valor ciclo a ciclo.
    Date: 15/11/2026
    Owner: Victor Manuel Sandoval Maciel
**********************************************************************************************/
/* Apoyo en diapositiva "22 Stacks and Queues"- Pagina 20*/
module FiFo #(
    parameter Width,
    parameter Depth
)(
    input logic Clk,
    input logic Reset,
    input logic Push,
    input logic Pop,
    input logic [Width-1:0] DataInput,

    output logic [Width-1:0] DataOutput,
    output logic Full,
    output logic Empty
);
    
    logic [$clog2(Depth)-1:0] Write_Pointer; 
    logic [$clog2(Depth)-1:0] Read_Pointer;
    logic [$clog2(Depth)-1:0] Read_Pointer_Next;
    logic [$clog2(Depth+1)-1:0] Count;   // cuenta hasta Depth
    
    logic PushOk; 
    logic PopOk;

/* Flag handler */
    assign Full = (Count == Depth);

    assign PushOk = Push && !Full;      // ignora push por que Full
    assign PopOk = Pop && !Empty;       // ignora pop por que Empty

/* Siguiente apuntador de la lectura */
    always_comb begin
        Read_Pointer_Next = Read_Pointer;
        if(PopOk == 1'b1)begin
            if (Read_Pointer == Depth -1)
                Read_Pointer_Next = '0;
            else
                Read_Pointer_Next = Read_Pointer + 1;
        end
    end

/* Apuntadores y Contador */
    always_ff @(posedge Clk or negedge Reset) begin
        if (Reset == 1'b0) begin
            Write_Pointer <= 0;
            Read_Pointer <= 0;
            Count <= 0;
            Empty <= 1'b1;

        end else begin
            if (PushOk) begin
                if(Write_Pointer == Depth - 1) Write_Pointer <= 0;
                else Write_Pointer <= Write_Pointer + 1;
            end

            if (PopOk) begin
                if(Read_Pointer == Depth-1) Read_Pointer <= 0;
                else Read_Pointer <= Read_Pointer + 1;
            end

            Count <= Count + PushOk - PopOk;

/* Empty registrado: baja al meter un dato, sube al sacar el ultimo */
            if ((PushOk == 1'b1) && (PopOk == 1'b0))
                Empty <= 1'b0;
            else if ((PopOk == 1'b1) && (PushOk == 1'b0) && (Count == 1))
                Empty <= 1'b1;
        end
    end
/* RAM memory */
    Ram #( .Width_Ram(Width), .Depth_Ram(Depth)) ram (
        .clk(Clk), .Write_en(PushOk), .Write_addres(Write_Pointer), .Read_addres(Read_Pointer_Next), .Data_In(DataInput),
        .Data_Out(DataOutput)
    );

endmodule