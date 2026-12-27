import { Button, DatePicker, Form, Input, Layout, Menu, Table } from 'antd'
import { HomeOutlined, UserOutlined } from '@ant-design/icons'
import { groupBy, sumBy } from 'lodash-es'
import { format } from 'date-fns'
import { Line, LineChart, XAxis, YAxis } from 'recharts'

const rows = Array.from({ length: 50 }, (_, i) => ({ key: i, g: i % 5, v: i * 3 }))
const sums = Object.entries(groupBy(rows, 'g')).map(([g, r]) => ({ g, v: sumBy(r, 'v') }))

export default function App() {
  return (
    <Layout>
      <Menu items={[{ key: 'a', icon: <HomeOutlined />, label: 'Home' }, { key: 'b', icon: <UserOutlined />, label: format(new Date(), 'PPP') }]} />
      <Form><Form.Item label="x"><Input /></Form.Item><DatePicker /><Button type="primary">Go</Button></Form>
      <Table dataSource={rows} columns={[{ dataIndex: 'g' }, { dataIndex: 'v' }]} />
      <LineChart width={400} height={200} data={sums}><XAxis dataKey="g" /><YAxis /><Line dataKey="v" /></LineChart>
    </Layout>
  )
}
