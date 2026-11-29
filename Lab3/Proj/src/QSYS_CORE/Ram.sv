/******      
*       Descripcion
*   Memoria de doble puerto con un puerto, uno de escritura y otro de lectura, parametrizable en ancho (Width_Ram) y profundidad (Depth_Ram).
*       Parametros
*   Width_Ram       Ancho del dato en bits
*   Depth_Ram       Numero de posiciones de la memoria
*       Entradas
*   clk                                     Reloj
*   Write_addres [$clog2(Depth_Ram)-1:0]    Dirección donde se escribe
*   Read_addres [$clog2(Depth_Ram)-1:0]     Dirección de donde se lee
*   data_In [Width_Ram-1:0]                 Dato a escribir
*   Write_en                                Habilita la escritura
*       Salidas
*   Data_Out [Width_Ram-1:0]                Dato leido (sale un ciclo despues)
******/
module Ram #(
    parameter Width_Ram, 
    parameter Depth_Ram
)(
    input logic clk,
    input logic [$clog2(Depth_Ram)-1:0] Write_addres,
    input logic [$clog2(Depth_Ram)-1:0] Read_addres,
    input logic [Width_Ram-1:0] Data_In,
    input logic Write_en,

    output logic [Width_Ram-1:0] Data_Out
);
    logic [Width_Ram-1:0] mem [Depth_Ram];


    always_ff @(posedge clk) begin
        if(Write_en == 1'b1)
            mem[Write_addres] <= Data_In;

        if( (Write_en == 1'b1) && (Write_addres == Read_addres) )
            Data_Out <= Data_In;
        else
            Data_Out <= mem[Read_addres];
    end

endmodule