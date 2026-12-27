from setuptools import setup

package_name = 'grimlock_subscriber'

setup(
    name=package_name,
    version='0.1.0',
    packages=[package_name],
    data_files=[
        ('share/ament_index/resource_index/packages', ['resource/' + package_name]),
        ('share/' + package_name, ['package.xml']),
    ],
    install_requires=['setuptools', 'numpy'],
    tests_require=['pytest'],
    maintainer='Grimlock Maintainers',
    maintainer_email='maintainers@example.com',
    description='Double incoming differences and report their moving average.',
    license='TODO',
    entry_points={
        'console_scripts': ['subscriber = grimlock_subscriber.subscriber:main'],
    },
)
