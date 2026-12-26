// Four simpler ways to sort things into classes, to see whether a neural network earns its place.
// Each one learns from the same rows as a network and answers with a class number.
using System;
using System.Collections.Generic;
using System.Linq;

namespace PSNeuron
{
    public abstract class Classifier
    {
        public abstract string Name { get; }
        public int Classes { get; private set; }
        protected abstract void Study(Dataset data, int[] answers);
        public abstract int Answer(float[] row);

        public void Learn(Dataset data)
        {
            Classes = Math.Max(2, data.OutputCount);
            Study(data, data.Targets.Select(ScoreCard.ClassOf).ToArray());
        }

        public ScoreCard Score(Dataset data)
        {
            return new ScoreCard(data.Targets.Select(ScoreCard.ClassOf).ToArray(), data.Inputs.Select(Answer).ToArray(), Classes);
        }
    }

    /// <summary>
    /// Asks how common each input value is within each class, and multiplies those chances as if the
    /// inputs had nothing to do with each other. That assumption is the "naive" part.
    /// </summary>
    public sealed class NaiveBayes : Classifier
    {
        public override string Name { get { return "Naive Bayes"; } }
        /// <summary>True when every input is 0 or 1, such as "does this word occur?".</summary>
        public bool YesNo { get; private set; }
        double[] start;
        // For yes/no inputs: what a 1 and what a 0 add. For numbers: the average and the spread.
        double[][] first, second;

        protected override void Study(Dataset data, int[] answers)
        {
            int inputs = data.InputCount;
            YesNo = data.Inputs.All(row => row.All(v => v == 0f || v == 1f));
            start = new double[Classes]; first = new double[Classes][]; second = new double[Classes][];
            var rows = new double[Classes];
            foreach (int c in answers) rows[c]++;
            for (int c = 0; c < Classes; c++)
            {
                start[c] = rows[c] == 0 ? double.NegativeInfinity : Math.Log(rows[c] / answers.Length);
                first[c] = new double[inputs]; second[c] = new double[inputs];
            }
            for (int r = 0; r < answers.Length; r++)
                for (int i = 0; i < inputs; i++) { double v = data.Inputs[r][i]; first[answers[r]][i] += v; second[answers[r]][i] += v * v; }
            double widest = 0;
            for (int c = 0; c < Classes; c++)
                for (int i = 0; i < inputs; i++)
                {
                    if (YesNo)
                    {
                        // One made-up row with and one without, so that nothing counts as impossible.
                        double share = (first[c][i] + 1) / (rows[c] + 2);
                        first[c][i] = Math.Log(share); second[c][i] = Math.Log(1 - share);
                        continue;
                    }
                    double n = Math.Max(1, rows[c]), mean = first[c][i] / n;
                    second[c][i] = Math.Max(0, second[c][i] / n - mean * mean);
                    first[c][i] = mean;
                    widest = Math.Max(widest, second[c][i]);
                }
            // A little extra spread, or an input that never changes within a class would decide everything.
            if (!YesNo) foreach (double[] s in second) for (int i = 0; i < inputs; i++) s[i] += 0.01 * widest + 1e-9;
        }

        public override int Answer(float[] row)
        {
            int best = 0;
            double most = double.NegativeInfinity;
            for (int c = 0; c < Classes; c++)
            {
                double sum = start[c];
                if (!double.IsNegativeInfinity(sum))
                    for (int i = 0; i < row.Length; i++)
                    {
                        if (YesNo) { sum += row[i] * first[c][i] + (1 - row[i]) * second[c][i]; continue; }
                        double away = row[i] - first[c][i];
                        sum -= 0.5 * (Math.Log(2 * Math.PI * second[c][i]) + away * away / second[c][i]);
                    }
                if (sum > most) { most = sum; best = c; }
            }
            return best;
        }
    }

    /// <summary>
    /// Adds up the inputs with one set of weights per class. It is a neural network without hidden
    /// layers, so the network's own code trains it.
    /// </summary>
    public sealed class LogisticRegression : Classifier
    {
        public override string Name { get { return "Logistic regression"; } }
        public FastNetwork Network { get; private set; }

        protected override void Study(Dataset data, int[] answers)
        {
            var targets = answers.Select(c => { var t = new float[Classes]; t[c] = 1; return t; }).ToArray();
            Network = new FastNetwork(new[] { data.InputCount, Classes }, "tanh", "Softmax", 0.1f, 1);
            // Many rounds for small problems, fewer for large ones, so that it takes a second at most.
            int rounds = (int)Math.Clamp(3e8 / ((double)data.Count * data.InputCount * Classes), 20, 1000);
            Network.UseOptions(new TrainingOptions { Schedule = "Cosine", ScheduleEpochs = rounds });
            Network.TrainFor(new Dataset(data.Inputs, targets), rounds, double.MaxValue);
        }

        public override int Answer(float[] row) { return FastNetwork.Largest(Network.Predict(row)); }
    }

    /// <summary>
    /// A chain of yes or no questions. Each question is the one that separates the classes best
    /// among the rows that get that far.
    /// </summary>
    public sealed class DecisionTree : Classifier
    {
        sealed class Node { public int Input, Class, Rows; public float Limit; public Node Yes, No; }

        public override string Name { get { return "Decision tree"; } }
        /// <summary>The most questions in a row it is allowed to ask.</summary>
        public int MostQuestions { get; private set; }
        public int Questions { get; private set; }
        /// <summary>The most questions in a row that this tree really asks.</summary>
        public int Deepest { get; private set; }
        Node top;

        public DecisionTree() : this(12) { }
        public DecisionTree(int mostQuestions) { MostQuestions = mostQuestions; }

        protected override void Study(Dataset data, int[] answers)
        {
            Questions = Deepest = 0;
            top = Grow(data.Inputs, answers, Enumerable.Range(0, answers.Length).ToArray(), 0);
        }

        Node Grow(float[][] x, int[] y, int[] rows, int depth)
        {
            var count = new int[Classes];
            foreach (int r in rows) count[y[r]]++;
            var node = new Node { Class = Array.IndexOf(count, count.Max()), Rows = rows.Length, Input = -1 };
            if (depth >= MostQuestions || count.Max() == rows.Length) return node;

            // Gini: how mixed a group is. The best question leaves the least mixed groups behind.
            double least = double.MaxValue;
            var keys = new float[rows.Length];
            var sorted = new int[rows.Length];
            var low = new int[Classes];
            for (int i = 0; i < x[0].Length; i++)
            {
                for (int k = 0; k < rows.Length; k++) { keys[k] = x[rows[k]][i]; sorted[k] = rows[k]; }
                Array.Sort(keys, sorted);
                if (keys[0] == keys[keys.Length - 1]) continue;
                Array.Clear(low, 0, low.Length);
                double lowSquares = 0, highSquares = count.Sum(c => (double)c * c);
                for (int k = 0; k < rows.Length - 1; k++)
                {
                    int c = y[sorted[k]], high = count[c] - low[c];
                    lowSquares += 2.0 * low[c] + 1;
                    highSquares -= 2.0 * high - 1;
                    low[c]++;
                    if (keys[k] == keys[k + 1]) continue;
                    double mixed = rows.Length - lowSquares / (k + 1) - highSquares / (rows.Length - k - 1);
                    if (mixed >= least - 1e-9) continue;
                    least = mixed; node.Input = i; node.Limit = (keys[k] + keys[k + 1]) / 2;
                }
            }
            if (node.Input < 0) return node;
            Questions++;
            Deepest = Math.Max(Deepest, depth + 1);
            node.Yes = Grow(x, y, rows.Where(r => x[r][node.Input] > node.Limit).ToArray(), depth + 1);
            node.No = Grow(x, y, rows.Where(r => x[r][node.Input] <= node.Limit).ToArray(), depth + 1);
            return node;
        }

        public override int Answer(float[] row)
        {
            Node n = top;
            while (n.Input >= 0) n = row[n.Input] > n.Limit ? n.Yes : n.No;
            return n.Class;
        }

        /// <summary>The questions it asks for one row, in order: { input, 1 for yes or 0 for no }, and the limit of each.</summary>
        public List<KeyValuePair<int, bool>> Path(float[] row, List<float> limits)
        {
            var path = new List<KeyValuePair<int, bool>>();
            for (Node n = top; n.Input >= 0;)
            {
                bool yes = row[n.Input] > n.Limit;
                path.Add(new KeyValuePair<int, bool>(n.Input, yes));
                if (limits != null) limits.Add(n.Limit);
                n = yes ? n.Yes : n.No;
            }
            return path;
        }
    }

    /// <summary>
    /// Keeps every example. For a new row it finds the most similar ones and goes with the class
    /// that most of them have.
    /// </summary>
    public sealed class NearestNeighbors : Classifier
    {
        public override string Name { get { return "Nearest neighbors"; } }
        /// <summary>How many neighbors get a vote.</summary>
        public int Votes { get; private set; }
        readonly int wanted;
        float[][] kept;
        int[] classes;

        public NearestNeighbors() : this(5) { }
        public NearestNeighbors(int votes) { if (votes < 1) throw new ArgumentException("At least one neighbor has to vote."); wanted = votes; }

        protected override void Study(Dataset data, int[] answers)
        {
            kept = data.Inputs; classes = answers;
            // With only a handful of examples, five votes would reach too far.
            Votes = answers.Length < 4 * wanted ? 1 : wanted;
        }

        /// <summary>The rows most like this one, closest first.</summary>
        public int[] Closest(float[] row)
        {
            var best = new int[Votes];
            var away = new float[Votes];
            int found = 0;
            for (int r = 0; r < kept.Length; r++)
            {
                float d = Distance(row, kept[r]);
                if (found == Votes && d >= away[found - 1]) continue;
                int at = found < Votes ? found++ : found - 1;
                for (; at > 0 && away[at - 1] > d; at--) { away[at] = away[at - 1]; best[at] = best[at - 1]; }
                away[at] = d; best[at] = r;
            }
            return best;
        }

        static float Distance(float[] a, float[] b)
        {
            float sum = 0;
            for (int i = 0; i < a.Length; i++) { float d = a[i] - b[i]; sum += d * d; }
            return sum;
        }

        public override int Answer(float[] row)
        {
            var votes = new int[Classes];
            int[] closest = Closest(row);
            foreach (int r in closest) votes[classes[r]]++;
            // In a tie, the closest of the tied classes wins.
            return classes[closest.First(r => votes[classes[r]] == votes.Max())];
        }
    }
}
