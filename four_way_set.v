`include "cache_line.v"

module four_way_set #(
    parameter ADDRESS_WORD_SIZE = 32,
    parameter TAG_SIZE = 19,
    parameter INDEX_SIZE = 7,
    parameter WORD_SIZE = 8
) (
    input clk,
    input rst_b,
    input [ADDRESS_WORD_SIZE-1:0] address_word,
    input try_read,
    input try_write,
    input cache_write,           // semnal de alocare (vine de la controller la miss)
    input [WORD_SIZE-1:0] write_data,
    input [511:0] ram_block_in,  // blocul adus din RAM la allocate
    output [WORD_SIZE-1:0] data,
    output [511:0] evict_block,  // blocul dirty trimis la RAM la evict
    output hit_miss,
    output [1:0] hit_index,
    output [1:0] victim_index,   // way-ul ales ca victima la miss
    output dirty_victim,         // daca victima e dirty (trebuie evict inainte)
    output valid_victim          // daca victima e valida
);

    wire [3:0] hit_vec;
    wire [3:0] valid_vec;
    wire [3:0] dirty_vec;
    wire [WORD_SIZE-1:0] data_vec [3:0];
    wire [511:0] full_block_vec [3:0];

    // ----------------------------------------------------------------
    // LRU: fiecare way are un contor de "varsta" pe 2 biti
    // La fiecare acces (hit sau allocate), contoarele se actualizeaza:
    //   - way-ul accesat primeste varsta 0 (cel mai recent)
    //   - celelalte ways care aveau varsta mai mica cresc cu 1
    // Victima = way-ul cu varsta cea mai mare (3 = cel mai vechi)
    // ----------------------------------------------------------------
    reg [1:0] age [0:3];  // age[i] = varsta way-ului i

    // way-ul accesat acum (hit sau allocate)
    wire access_happens = (hit_miss && (try_read || try_write)) || cache_write;
    wire [1:0] accessed_way = cache_write ? victim_index : hit_index;

    integer j;
    always @(posedge clk or negedge rst_b) begin
        if (!rst_b) begin
            // la reset, initializam varstele 0,1,2,3 (ordine arbitrara)
            age[0] <= 2'd0;
            age[1] <= 2'd1;
            age[2] <= 2'd2;
            age[3] <= 2'd3;
        end else if (access_happens) begin
            for (j = 0; j < 4; j = j + 1) begin
                if (j == accessed_way)
                    age[j] <= 2'd0;          // cel mai recent
                else if (age[j] < age[accessed_way])
                    age[j] <= age[j] + 1;    // cei mai tineri imbatranesc
                // cei mai batrani decat accessed_way raman la fel
            end
        end
    end

    // Victima = way-ul cu varsta 3 (cel mai vechi)
    assign victim_index = (age[0] == 2'd3) ? 2'd0 :
                          (age[1] == 2'd3) ? 2'd1 :
                          (age[2] == 2'd3) ? 2'd2 : 2'd3;

    // ----------------------------------------------------------------
    // Instantiere cele 4 cache_line-uri
    // cache_write se aplica doar pe victim_index (la allocate/miss)
    // ----------------------------------------------------------------
    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : cache_lines
            cache_line line (
                .clk(clk),
                .rst_b(rst_b),
                .addr(address_word),
                .try_read(try_read),
                .try_write(try_write),
                .cache_write(cache_write & (victim_index == i)), // FIX CRITIC
                .ram_block_in(ram_block_in),
                .write_data(write_data),
                .hit(hit_vec[i]),
                .valid(valid_vec[i]),
                .dirty(dirty_vec[i]),
                .data_out(data_vec[i]),
                .full_block_out(full_block_vec[i])
            );
        end
    endgenerate

    // Hit detection
    assign hit_miss   = |hit_vec;
    assign hit_index  = hit_vec[0] ? 2'd0 :
                        hit_vec[1] ? 2'd1 :
                        hit_vec[2] ? 2'd2 : 2'd3;

    // Datele returnate la hit
    assign data = data_vec[hit_index];

    // Informatii despre victima (pentru controller: evict inainte de allocate?)
    assign dirty_victim = dirty_vec[victim_index];
    assign valid_victim = valid_vec[victim_index];

    // Blocul victimei trimis la RAM la evict
    assign evict_block = full_block_vec[victim_index];

endmodule
