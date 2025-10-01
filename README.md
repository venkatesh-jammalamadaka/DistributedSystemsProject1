**Instructions to run the program**
1. unzip the project file
2. go into /lukas
3. now run:

  gleam build (to compile)
  gleam run -- N k


**Introduction**

This program calculates the sum of consecutive square numbers and checks whether the sum is a perfect square, leveraging parallelism through multiple actors on the BEAM (Gleam). The program takes two arguments: N and K. N is the maximum starting index to test, and K is the sequence length of consecutive squares. The calculation is split into sub-tasks (chunks), and workers process these in parallel.

**Work Unit Size:**

The size of the work unit is critical to achieving optimal parallelism. In this implementation, the work unit (chunk) size is chosen dynamically as:

chunk_size = ceil(N / (workers + 2)), rounded up to the nearest 500

This keeps the task queue slightly longer than the worker count (for load balancing) without creating too many tiny tasks (which would increase messaging overhead).

**How Work Unit Size Was Determined:**

We tested constant chunk sizes (e.g., 100, 500, 1000) and dynamic schemes. Using ≈ N/(workers+2) produced the one of best real time by:

Keeping all workers busy (extra 1–2 chunks beyond workers)
Avoiding excessive message overhead from very small chunks
Scaling smoothly as N and the number of workers change

We also tried square root of N as chink size, but the results were not very different and the N/(workers+2) worked for the use case we were given

**The result of running program for 1000000 4** 

No solution found

=== METRICS (OS style) ===
Real Time: 0.023 s
CPU Time: 0.144 s
CPU/Real: 6.260869565217391
Efficiency: 52.17391304347826% (this is basicaly how many workers were fully utilized)

**The largest problem you managed to solve**

we tried for N= 1000000000 k=10 

venkatesh@Venkateshs-MacBook-Pro lukas % gleam run -- 1000000000 10 
   Compiled in 0.02s
    Running lukas.main
Using workers=12, chunk=71429000, chunks=14
No solution found

=== METRICS (OS style) ===
Real Time: 101.452 s
CPU Time: 854.235 s
CPU/Real: 8.420090289003667
Efficiency: 70.16741907503055%
