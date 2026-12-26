// Counts which answers get mixed up, because one number for "how many are right" can hide a lot.
using System;
using System.Linq;

namespace PSNeuron
{
    public sealed class ScoreCard
    {
        /// <summary>Counts[answer][said]: how often each right answer was met with each guess.</summary>
        public int[][] Counts { get; private set; }
        public int Rows { get; private set; }

        /// <summary>From the right answers and the guesses, both as class numbers from 0.</summary>
        public ScoreCard(int[] answers, int[] said, int classes)
        {
            if (answers == null || said == null || answers.Length != said.Length || answers.Length == 0)
                throw new ArgumentException("A score needs as many guesses as answers, and at least one.");
            Counts = new int[classes][];
            for (int c = 0; c < classes; c++) Counts[c] = new int[classes];
            for (int i = 0; i < answers.Length; i++)
            {
                if (answers[i] < 0 || answers[i] >= classes || said[i] < 0 || said[i] >= classes) throw new ArgumentException("Row " + i + " has a class outside 0 to " + (classes - 1) + ".");
                Counts[answers[i]][said[i]]++;
            }
            Rows = answers.Length;
        }

        /// <summary>A single output counts as class 1 from the limit up, and as class 0 below it.</summary>
        public static ScoreCard Of(FastNetwork net, Dataset data, double limit)
        {
            int[] answers = data.Targets.Select(ClassOf).ToArray();
            int[] said = data.Inputs.Select(x => { float[] o = net.Predict(x); return o.Length == 1 ? (o[0] >= limit ? 1 : 0) : FastNetwork.Largest(o); }).ToArray();
            return new ScoreCard(answers, said, Math.Max(2, data.OutputCount));
        }

        /// <summary>Which class a row of targets or outputs stands for.</summary>
        public static int ClassOf(float[] row) { return row.Length == 1 ? (row[0] >= 0.5f ? 1 : 0) : FastNetwork.Largest(row); }

        public int Really(int c) { return Counts[c].Sum(); }
        public int Said(int c) { return Counts.Sum(row => row[c]); }

        public double Accuracy { get { return (double)Enumerable.Range(0, Counts.Length).Sum(c => Counts[c][c]) / Rows; } }
        /// <summary>What always giving the most common answer would score.</summary>
        public double AlwaysTheSame { get { return (double)Enumerable.Range(0, Counts.Length).Max(c => Really(c)) / Rows; } }

        /// <summary>When it says c, how often is that true? Not a number if it never says c.</summary>
        public double Precision(int c) { return Said(c) == 0 ? double.NaN : (double)Counts[c][c] / Said(c); }
        /// <summary>Of all that really are c, how many does it find? Not a number if there are none.</summary>
        public double Recall(int c) { return Really(c) == 0 ? double.NaN : (double)Counts[c][c] / Really(c); }
        /// <summary>The harmonic mean of the two, which is only high when both are.</summary>
        public double F1(int c) { int all = Said(c) + Really(c); return all == 0 ? double.NaN : 2.0 * Counts[c][c] / all; }
        /// <summary>The average F1 of the classes that occur, each counting the same however rare it is.</summary>
        public double AverageF1 { get { return Enumerable.Range(0, Counts.Length).Where(c => Really(c) > 0).Average(c => F1(c)); } }

        /// <summary>The most frequent mix-up: { answer, said, times }, or null if there is none.</summary>
        public int[] WorstMixUp()
        {
            int[] worst = null;
            for (int a = 0; a < Counts.Length; a++)
                for (int s = 0; s < Counts.Length; s++)
                    if (a != s && Counts[a][s] > (worst == null ? 0 : worst[2])) worst = new[] { a, s, Counts[a][s] };
            return worst;
        }
    }
}
